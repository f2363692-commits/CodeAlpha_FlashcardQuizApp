import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flashcard_quiz_app/core/database/app_database.dart';
import 'package:flashcard_quiz_app/features/extraction/data/csv_extractor.dart';
import 'package:flashcard_quiz_app/features/extraction/data/docx_extractor.dart';
import 'package:flashcard_quiz_app/features/extraction/data/pptx_extractor.dart';
import 'package:flashcard_quiz_app/features/extraction/data/txt_markdown_extractor.dart';
import 'package:flashcard_quiz_app/features/extraction/data/unified_extraction_pipeline.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_knowledge_repository.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_storage_service.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/domain/document_models.dart';
import 'package:flashcard_quiz_app/features/nlp/domain/structure_aware_chunker.dart';
import 'package:flashcard_quiz_app/features/ocr_stt/data/hybrid_ocr_service.dart';
import 'package:flashcard_quiz_app/features/ocr_stt/data/ocr_stt_ingestion_service.dart';
import 'package:flashcard_quiz_app/features/ocr_stt/data/pdf_page_rasterizer.dart';
import 'package:flashcard_quiz_app/features/ocr_stt/domain/ocr_stt_models.dart';
import 'package:flashcard_quiz_app/features/search/data/adaptive_lexical_search_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _FakeRasterizerBridge implements PdfPageRasterizerBridge {
  final List<int> renderedPages = <int>[];

  @override
  bool get isSupportedOnCurrentPlatform => true;

  @override
  Future<PdfRasterizedPage> renderPage({
    required String pdfPath,
    required int pageNumber,
    required String outputPath,
    int dpi = 200,
  }) async {
    renderedPages.add(pageNumber);
    // Minimal 1x1 PNG header bytes
    final pngBytes = Uint8List.fromList(<int>[
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, // PNG sig
      0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, // IHDR
      0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
      0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53, 0xDE,
    ]);
    await File(outputPath).writeAsBytes(pngBytes, flush: true);
    return PdfRasterizedPage(
      pageNumber: pageNumber,
      imagePath: outputPath,
      width: 1200,
      height: 1600,
    );
  }
}

class _FakeOcrEngine implements LocalOcrEngine {
  @override
  String get engineId => 'fake_local_ocr';

  @override
  bool get supportsArabic => true;

  @override
  bool get supportsEnglish => true;

  @override
  Future<OcrEngineOutput> recognize(OcrPageInput page) async {
    if (page.pageNumber == 1) {
      return const OcrEngineOutput(
        text: 'مقدمة في الذكاء الاصطناعي وتعلم الآلة (Machine Learning Fundamentals)',
        confidence: 0.91,
        engineId: 'fake_local_ocr',
        detectedLanguage: 'mixed',
      );
    }
    // Page 2 simulates unreadable OCR output -> must be quarantined!
    return const OcrEngineOutput(
      text: '!!!@@@###\$\$\$%%%^^^&&&***~~~```|||',
      confidence: 0.80,
      engineId: 'fake_local_ocr',
      detectedLanguage: 'unknown',
    );
  }
}

void main() {
  String fixturePath(String name) {
    final direct = p.join('test', 'fixtures', 'extraction_benchmark', name);
    if (File(direct).existsSync()) return direct;
    return p.join('mobile', 'test', 'fixtures', 'extraction_benchmark', name);
  }

  group('Phase 3 Office, Encoding & Chunker Upgrades', () {
    test('CsvExtractor decodes Windows-1256 Arabic CSV without FormatException', () {
      const extractor = CsvExtractor();
      final res = extractor.extract(fixturePath('10_cp1256_arabic.csv'));
      expect(res.extractedUnits, greaterThan(0));
      expect(res.warnings.join(' '), contains('WARN_LEGACY_ENCODING_DECODED'));
      final text = res.chunks.map((c) => c.rawText).join('\n');
      expect(text, contains('التشفير المتماثل'));
      expect(text, contains('المفتاح الأساسي'));
    });

    test('TxtMarkdownExtractor decodes UTF-16LE Arabic file without FormatException', () {
      const extractor = TxtMarkdownExtractor();
      final res = extractor.extract(
        fixturePath('11_utf16le_arabic.txt'),
        isMarkdown: false,
      );
      expect(res.extractedUnits, greaterThan(0));
      expect(res.warnings.join(' '), contains('WARN_LEGACY_ENCODING_DECODED'));
      final text = res.chunks.map((c) => c.rawText).join('\n');
      expect(text, contains('قواعد البيانات'));
      expect(text, contains('Relational Databases'));
      expect(text, contains('Normalization'));
    });

    test('DocxExtractor extracts <w:sdt>, deduplicates <mc:Fallback>, and maps localized styles', () {
      const extractor = DocxExtractor();
      final res = extractor.extract(fixturePath('06b_word_sdt_alternate_ar_en.docx'));
      expect(res.sections, isNotEmpty);
      final combined = res.chunks.map((c) => c.rawText).join('\n');
      expect(combined, contains('الفصل الأول'));
      expect(combined, contains('الفصل الأول'));
      expect(combined, contains('النص الحقيقي الفريد في مربع النص TextBox'));
      expect(
        'النص الحقيقي الفريد في مربع النص TextBox'.allMatches(combined).length,
        equals(1),
      );
      expect(combined, contains('Content Control TCP/IP'));
    });

    test('PptxExtractor extracts SmartArt diagram nodes from ppt/diagrams/data*.xml', () {
      const extractor = PptxExtractor();
      final res = extractor.extract(fixturePath('08_pptx_tables_smartart.pptx'));
      final combined = res.chunks.map((c) => c.rawText).join('\n');
      expect(combined, contains('BM25 Index'));
      expect(combined, contains('FSRS-5'));
    });

    test('StructureAwareChunker actually prepends overlap tail when has_overlap_context is true', () {
      const chunker = StructureAwareChunker(
        config: ChunkingConfig(maxTokensPerChunk: 20, overlapTokens: 5),
      );
      final units = <ExtractedChunkRecord>[
        ExtractedChunkRecord(
          chunkIndex: 0,
          sectionLocalKey: 's1',
          contentType: 'text',
          rawText: List<String>.generate(15, (i) => 'alpha_$i').join(' '),
          normalizedText: List<String>.generate(15, (i) => 'alpha_$i').join(' '),
          tokenCountEst: 15,
          sourceLocator: const {'page': 1},
        ),
        ExtractedChunkRecord(
          chunkIndex: 1,
          sectionLocalKey: 's1',
          contentType: 'text',
          rawText: List<String>.generate(15, (i) => 'beta_$i').join(' '),
          normalizedText: List<String>.generate(15, (i) => 'beta_$i').join(' '),
          tokenCountEst: 15,
          sourceLocator: const {'page': 2},
        ),
      ];

      final chunked = chunker.chunkUnits(units);
      expect(chunked.length, equals(2));
      expect(chunked[1].sourceLocator['has_overlap_context'], isTrue);
      // Last 5 tokens of chunk 0 must actually be present in chunk 1's rawText
      expect(chunked[1].rawText, contains('alpha_14'));
      expect(chunked[1].rawText, contains('beta_0'));
    });
  });

  group('Phase 3 Android PdfRenderer Bridge & Safe Windows Degradation', () {
    test('MethodChannelPdfPageRasterizerBridge reports unavailable cleanly on non-Android hosts', () async {
      const bridge = MethodChannelPdfPageRasterizerBridge();
      if (!Platform.isAndroid) {
        expect(bridge.isSupportedOnCurrentPlatform, isFalse);
        await expectLater(
          () => bridge.renderPage(
            pdfPath: fixturePath('05_scanned_arabic_mixed.pdf'),
            pageNumber: 1,
            outputPath: p.join(Directory.systemTemp.path, 'unused.png'),
          ),
          throwsA(isA<PdfRasterizationUnavailableException>()),
        );
      }
    });

    test('processPdfNeedsOcrPages recovers healthy OCR page and quarantines garbled OCR output', () async {
      final tempDir = await Directory.systemTemp.createTemp('phase3_pdf_ocr_');
      final db = AppDatabase.forTesting();
      try {
        final storage = DocumentStorageService(rootDirProvider: () async => tempDir);
        final searchEngine = AdaptiveLexicalSearchEngine(db, dualIndexForParity: true);
        final docRepo = DocumentKnowledgeRepository(
          db,
          storage,
          const UnifiedExtractionPipeline(),
          searchEngine: searchEngine,
          chunker: const StructureAwareChunker(),
        );

        final outcome = await docRepo.importAndExtractDocument(
          sourcePath: fixturePath('05_scanned_arabic_mixed.pdf'),
        );
        expect(outcome.extractionResult?.extractedUnits, equals(0));

        final stored = await docRepo.getDocument(outcome.documentId);
        final fakeBridge = _FakeRasterizerBridge();
        final rasterizer = PdfPageRasterizer(bridge: fakeBridge);
        final ocrService = HybridOcrService(localEngine: _FakeOcrEngine());
        final ingestion = OcrSttIngestionService(db, searchEngine: searchEngine);

        final batch = await ingestion.processPdfNeedsOcrPages(
          documentId: outcome.documentId,
          pdfPath: stored!.localPath,
          rasterizer: rasterizer,
          ocrService: ocrService,
          allowCloudEscalation: false,
        );

        expect(fakeBridge.renderedPages, equals(<int>[1, 2]));
        expect(batch.totalUnits, equals(2));

        // Page 1 recovered cleanly and indexed for Arabic + English search
        final hits = await searchEngine.search('Machine Learning');
        expect(hits.map((h) => h.documentId), contains(outcome.documentId));

        final arHits = await searchEngine.search('الذكاء الاصطناعي');
        expect(arHits.map((h) => h.documentId), contains(outcome.documentId));

        // Page 2 had symbol soup OCR -> stored with low confidence (< 0.45) and excluded
        final chunks = await docRepo.getChunks(outcome.documentId);
        expect(chunks.length, equals(2));
        final healthy = chunks.where((c) => c.extractionConfidence >= 0.45).toList();
        final quarantined = chunks.where((c) => c.extractionConfidence < 0.45).toList();
        expect(healthy.length, equals(1));
        expect(quarantined.length, equals(1));

        final updatedDoc = await docRepo.getDocument(outcome.documentId);
        expect(updatedDoc?.extractionStatus, equals('partial'));
        expect(updatedDoc?.extractedUnits, equals(1));
      } finally {
        await db.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });
  });
}
