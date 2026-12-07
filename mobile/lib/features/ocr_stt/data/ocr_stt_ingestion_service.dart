import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../../nlp/domain/text_preprocessor.dart';
import '../../search/data/lexical_search_engine.dart';
import '../domain/ocr_stt_models.dart';
import 'hybrid_ocr_service.dart';
import 'hybrid_stt_service.dart';

/// Persists OCR (images & scanned PDF pages) and STT (chunked audio transcripts)
/// directly into the existing local Knowledge Base (`document_chunks` +
/// `document_unit_reports`) and updates `LexicalSearchEngine`, WITHOUT modifying
/// Phase 1's extractors or `FlashcardRepository` / `FSRS-5`.
class OcrSttIngestionService {
  OcrSttIngestionService(
    this._db, {
    LexicalSearchEngine? searchEngine,
    TextPreprocessor? preprocessor,
    Uuid? uuid,
  })  : _searchEngine = searchEngine,
        _preprocessor = preprocessor ?? const TextPreprocessor(),
        _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final LexicalSearchEngine? _searchEngine;
  final TextPreprocessor _preprocessor;
  final Uuid _uuid;

  Future<void> ingestOcrBatch({
    required String documentId,
    required OcrBatchResult batch,
  }) async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final existingChunks = await (_db.select(_db.documentChunks)
          ..where((c) => c.documentId.equals(documentId)))
        .get();
    var nextChunkIdx = existingChunks.length;

    await _db.transaction(() async {
      for (final unit in batch.units) {
        if (unit.succeeded && unit.text.trim().isNotEmpty) {
          final norm = _preprocessor.normalizeForSearch(unit.text);
          final tokEst = (unit.text.length / 3.5).ceil();
          await _db.into(_db.documentChunks).insert(
                DocumentChunksCompanion.insert(
                  id: _uuid.v4(),
                  documentId: documentId,
                  chunkIndex: nextChunkIdx++,
                  contentType: 'ocr_page',
                  rawText: unit.text,
                  normalizedText: norm,
                  tokenCountEst: Value(tokEst),
                  sourceLocatorJson: unit.sourceLocatorJson,
                  extractionConfidence: Value(unit.confidence),
                  needsVisualAi: Value(!unit.escalatedToCloud && unit.confidence < 0.72),
                  createdAt: nowMs,
                ),
              );
        }

        await _db.into(_db.documentUnitReports).insert(
              DocumentUnitReportsCompanion.insert(
                id: _uuid.v4(),
                documentId: documentId,
                unitIndex: unit.unitIndex,
                unitType: 'ocr_page',
                sourceLocatorJson: unit.sourceLocatorJson,
                status: unit.succeeded ? 'extracted' : 'failed',
                warningCode: Value(
                  unit.warnings.isEmpty ? null : unit.warnings.join(','),
                ),
                errorDetail: Value(unit.errorDetail),
                isRecoverable: Value(unit.isRecoverable),
                createdAt: nowMs,
              ),
            );
      }

      final status = batch.failedUnits == 0
          ? 'completed'
          : (batch.extractedUnits > 0 ? 'partial' : 'failed');
      await (_db.update(_db.documents)..where((d) => d.id.equals(documentId)))
          .write(
        DocumentsCompanion(
          extractionStatus: Value(status),
          totalUnits: Value(batch.totalUnits),
          extractedUnits: Value(batch.extractedUnits),
          warningsJson: Value(
            batch.warnings.isEmpty ? null : jsonEncode(batch.warnings),
          ),
          updatedAt: Value(nowMs),
        ),
      );
    });

    if (_searchEngine != null) {
      await _searchEngine.indexDocument(documentId);
    }
  }

  Future<void> ingestSttBatch({
    required String documentId,
    required SttBatchResult batch,
  }) async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final existingChunks = await (_db.select(_db.documentChunks)
          ..where((c) => c.documentId.equals(documentId)))
        .get();
    var nextChunkIdx = existingChunks.length;

    await _db.transaction(() async {
      for (final seg in batch.segments) {
        if (seg.succeeded && seg.transcript.trim().isNotEmpty) {
          final norm = _preprocessor.normalizeForSearch(seg.transcript);
          final tokEst = (seg.transcript.length / 3.5).ceil();
          await _db.into(_db.documentChunks).insert(
                DocumentChunksCompanion.insert(
                  id: _uuid.v4(),
                  documentId: documentId,
                  chunkIndex: nextChunkIdx++,
                  contentType: 'stt_transcript_segment',
                  rawText: seg.transcript,
                  normalizedText: norm,
                  tokenCountEst: Value(tokEst),
                  sourceLocatorJson: seg.sourceLocatorJson,
                  extractionConfidence: Value(seg.confidence),
                  needsVisualAi: const Value(false),
                  createdAt: nowMs,
                ),
              );
        }

        await _db.into(_db.documentUnitReports).insert(
              DocumentUnitReportsCompanion.insert(
                id: _uuid.v4(),
                documentId: documentId,
                unitIndex: seg.segmentIndex,
                unitType: 'audio_segment',
                sourceLocatorJson: seg.sourceLocatorJson,
                status: seg.succeeded ? 'extracted' : 'failed',
                warningCode: Value(
                  seg.warnings.isEmpty ? null : seg.warnings.join(','),
                ),
                errorDetail: Value(seg.errorDetail),
                isRecoverable: Value(seg.isRecoverable),
                createdAt: nowMs,
              ),
            );
      }

      final status = batch.failedSegments == 0
          ? 'completed'
          : (batch.extractedSegments > 0 ? 'partial' : 'failed');
      await (_db.update(_db.documents)..where((d) => d.id.equals(documentId)))
          .write(
        DocumentsCompanion(
          extractionStatus: Value(status),
          totalUnits: Value(batch.totalSegments),
          extractedUnits: Value(batch.extractedSegments),
          warningsJson: Value(
            batch.warnings.isEmpty ? null : jsonEncode(batch.warnings),
          ),
          updatedAt: Value(nowMs),
        ),
      );
    });

    if (_searchEngine != null) {
      await _searchEngine.indexDocument(documentId);
    }
  }

  /// Processes an imported image document through [HybridOcrService] and
  /// ingests extracted text + source locators idempotently (safe for retries
  /// without duplicating documents or chunks).
  Future<OcrBatchResult> processImageDocument({
    required String documentId,
    required String filePath,
    required String mimeType,
    required HybridOcrService ocrService,
    required bool allowCloudEscalation,
    bool expectedArabic = true,
  }) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw FileSystemException('Image file not found for OCR.', filePath);
    }
    final bytes = await file.readAsBytes();
    final batch = await ocrService.processPages(
      pages: <OcrPageInput>[
        OcrPageInput(
          unitIndex: 0,
          imageBytes: bytes,
          mimeType: mimeType,
          pageNumber: 1,
          imageIndex: 0,
          expectedArabic: expectedArabic,
        ),
      ],
      allowCloudEscalation: allowCloudEscalation,
    );

    // Idempotent retry cleanup: clear previous OCR chunks & unit reports for
    // this document before writing fresh outcomes (never touches original file).
    await _db.transaction(() async {
      await (_db.delete(_db.documentChunks)
            ..where(
              (c) =>
                  c.documentId.equals(documentId) &
                  c.contentType.equals('ocr_page'),
            ))
          .go();
      await (_db.delete(_db.documentUnitReports)
            ..where((r) => r.documentId.equals(documentId)))
          .go();
    });

    await ingestOcrBatch(documentId: documentId, batch: batch);
    return batch;
  }

  /// Processes an imported audio document (`.mp3`, `.wav`, `.m4a`, `.aac`, `.ogg`)
  /// via [AudioSegmentSplitter] + [HybridSttService] and ingests timestamped
  /// transcript segments idempotently (safe for retries without duplicates).
  Future<SttBatchResult> processAudioDocument({
    required String documentId,
    required String filePath,
    required String mimeType,
    required HybridSttService sttService,
    required bool allowCloudEscalation,
    int? estimatedDurationMs,
    AudioSegmentSplitter splitter = const AudioSegmentSplitter(),
  }) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw FileSystemException('Audio file not found for STT.', filePath);
    }
    final bytes = await file.readAsBytes();
    final ext = p.extension(filePath).toLowerCase().replaceFirst('.', '');
    // Conservative duration estimate (~16 KB/sec for compressed speech, min 5s)
    // when container duration metadata is unavailable.
    final durationMs = estimatedDurationMs ??
        (bytes.isEmpty ? 0 : ((bytes.length / 16000.0) * 1000).round().clamp(5000, 3600000));

    final segments = splitter.splitBytes(
      audioBytes: bytes,
      totalDurationMs: durationMs,
      audioFormat: ext,
      mimeType: mimeType,
    );

    final batch = await sttService.transcribeSegments(
      segments: segments,
      allowCloudEscalation: allowCloudEscalation,
    );

    // Idempotent retry cleanup: clear previous STT chunks & unit reports for
    // this document before writing fresh outcomes (never touches original file).
    await _db.transaction(() async {
      await (_db.delete(_db.documentChunks)
            ..where(
              (c) =>
                  c.documentId.equals(documentId) &
                  c.contentType.equals('stt_transcript_segment'),
            ))
          .go();
      await (_db.delete(_db.documentUnitReports)
            ..where((r) => r.documentId.equals(documentId)))
          .go();
    });

    await ingestSttBatch(documentId: documentId, batch: batch);
    return batch;
  }
}
