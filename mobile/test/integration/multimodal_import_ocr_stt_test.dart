import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:flashcard_quiz_app/core/database/app_database.dart';
import 'package:flashcard_quiz_app/features/extraction/data/unified_extraction_pipeline.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_knowledge_repository.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_storage_service.dart';
import 'package:flashcard_quiz_app/features/ocr_stt/data/hybrid_ocr_service.dart';
import 'package:flashcard_quiz_app/features/ocr_stt/data/hybrid_stt_service.dart';
import 'package:flashcard_quiz_app/features/ocr_stt/data/ocr_stt_ingestion_service.dart';
import 'package:flashcard_quiz_app/features/ocr_stt/domain/ocr_stt_models.dart';
import 'package:flashcard_quiz_app/features/search/data/dart_bm25_table_lexical_engine.dart';

class _MockLocalOcrEngine implements LocalOcrEngine {
  _MockLocalOcrEngine({this.shouldFail = false});

  bool shouldFail;
  int calls = 0;

  @override
  String get engineId => 'mock_local_ocr_ar_en';
  @override
  bool get supportsArabic => true;
  @override
  bool get supportsEnglish => true;

  @override
  Future<OcrEngineOutput> recognize(OcrPageInput page) async {
    calls++;
    if (shouldFail) {
      throw StateError('Simulated local OCR failure');
    }
    return const OcrEngineOutput(
      text: 'المفتاح الأساسي Primary Key يحدد كل صف بشكل فريد',
      confidence: 0.94,
      engineId: 'mock_local_ocr_ar_en',
    );
  }
}

class _MockLocalSttEngine implements LocalSttEngine {
  _MockLocalSttEngine({this.shouldFail = false});

  bool shouldFail;
  int calls = 0;

  @override
  String get engineId => 'mock_local_stt_ar_en';
  @override
  bool get supportsArabic => true;
  @override
  bool get supportsEnglish => true;

  @override
  Future<SttEngineOutput> transcribe(AudioSegmentInput segment) async {
    calls++;
    if (shouldFail) {
      throw StateError('Simulated local STT failure');
    }
    return SttEngineOutput(
      transcript:
          'Segment ${segment.segmentIndex}: Spaced repetition التكرار المتباعد improves memory.',
      confidence: 0.91,
      engineId: 'mock_local_stt_ar_en',
    );
  }
}

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late DocumentStorageService storage;
  late DartBm25TableLexicalEngine lexical;
  late DocumentKnowledgeRepository docRepo;
  late OcrSttIngestionService ingestion;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('multimodal_import_test_');
    db = AppDatabase.forTesting();
    storage = DocumentStorageService(
      rootDirProvider: () async => Directory(p.join(tempDir.path, 'vault')),
    );
    lexical = DartBm25TableLexicalEngine(db);
    docRepo = DocumentKnowledgeRepository(
      db,
      storage,
      UnifiedExtractionPipeline(),
      searchEngine: lexical,
    );
    ingestion = OcrSttIngestionService(db, searchEngine: lexical);
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'Multimodal Image OCR: imports real PNG file, executes OCR, preserves file & source locator, and indexes text',
    () async {
      final pngFile = File(p.join(tempDir.path, 'lecture_slide.png'));
      // Minimal valid PNG header bytes
      await pngFile.writeAsBytes([137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13]);

      final outcome = await docRepo.importAndExtractDocument(
        sourcePath: pngFile.path,
      );
      final storedDoc = await docRepo.getDocument(outcome.documentId);
      expect(storedDoc, isNotNull);
      expect(await File(storedDoc!.localPath).exists(), isTrue);

      // Ensure default shouldFail=false is also exercised explicitly
      final mockOcr = _MockLocalOcrEngine(shouldFail: false);
      final ocrService = HybridOcrService(localEngine: mockOcr);
      final batch = await ingestion.processImageDocument(
        documentId: outcome.documentId,
        filePath: storedDoc.localPath,
        mimeType: 'image/png',
        ocrService: ocrService,
        allowCloudEscalation: false,
      );

      expect(mockOcr.calls, 1);
      expect(batch.extractedUnits, 1);
      final chunks = await docRepo.getChunks(outcome.documentId);
      expect(chunks.length, 1);
      expect(chunks.first.contentType, 'ocr_page');
      expect(chunks.first.rawText, contains('Primary Key'));
      expect(chunks.first.sourceLocatorJson, contains('"page":1'));

      final updatedDoc = await docRepo.getDocument(outcome.documentId);
      expect(updatedDoc!.extractionStatus, 'completed');

      final searchHits = await lexical.search(
        'Primary Key',
        documentIds: [outcome.documentId],
      );
      expect(searchHits, isNotEmpty);
    },
  );

  test(
    'Multimodal Audio STT: imports real MP3, splits long audio, transcribes with timestamps, handles failure & idempotent retry without duplicates',
    () async {
      final mp3File = File(p.join(tempDir.path, 'lecture_audio.mp3'));
      await mp3File.writeAsBytes(List<int>.filled(48000, 7));

      final outcome = await docRepo.importAndExtractDocument(
        sourcePath: mp3File.path,
      );
      final storedDoc = await docRepo.getDocument(outcome.documentId);
      expect(storedDoc, isNotNull);

      // 1. First attempt fails (e.g., offline / no cloud consent) — original file preserved, NOT marked completed
      final failingStt = _MockLocalSttEngine(shouldFail: true);
      final sttServiceFail = HybridSttService(localEngine: failingStt);
      final failedBatch = await ingestion.processAudioDocument(
        documentId: outcome.documentId,
        filePath: storedDoc!.localPath,
        mimeType: 'audio/mpeg',
        sttService: sttServiceFail,
        allowCloudEscalation: false,
        estimatedDurationMs: 125000, // forces multi-segment chunking
      );
      expect(failedBatch.extractedSegments, 0);
      expect(failedBatch.failedSegments, greaterThan(1));
      expect((await docRepo.getDocument(outcome.documentId))!.extractionStatus, 'failed');
      expect(await File(storedDoc.localPath).exists(), isTrue);

      // 2. Retry succeeds — NO duplicate documents and NO duplicate chunks
      final okStt = _MockLocalSttEngine(shouldFail: false);
      final sttServiceOk = HybridSttService(localEngine: okStt);
      final okBatch = await ingestion.processAudioDocument(
        documentId: outcome.documentId,
        filePath: storedDoc.localPath,
        mimeType: 'audio/mpeg',
        sttService: sttServiceOk,
        allowCloudEscalation: false,
        estimatedDurationMs: 125000,
      );

      expect(okBatch.extractedSegments, okBatch.totalSegments);
      expect(okBatch.totalSegments, greaterThanOrEqualTo(2));

      final allDocs = await docRepo.listActiveDocuments();
      expect(allDocs.length, 1);

      final chunks = await docRepo.getChunks(outcome.documentId);
      expect(chunks.length, okBatch.totalSegments);
      expect(chunks.first.contentType, 'stt_transcript_segment');
      expect(chunks.first.sourceLocatorJson, contains('"start_ms":0'));
      expect(chunks.first.rawText, contains('التكرار المتباعد'));
      expect((await docRepo.getDocument(outcome.documentId))!.extractionStatus, 'completed');
    },
  );
}
