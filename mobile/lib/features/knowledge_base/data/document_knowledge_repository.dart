import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../../extraction/data/unified_extraction_pipeline.dart';
import '../../nlp/domain/structure_aware_chunker.dart';
import '../../search/data/lexical_search_engine.dart';
import '../domain/document_models.dart';
import 'document_storage_service.dart';

/// Repository orchestrating local Document Knowledge Base persistence:
/// - SHA-256 deduplication before disk staging & extraction.
/// - Deterministic structure-aware chunking & lexical index updates.
/// - Atomic transactional storage of `documents`, `document_sections`,
///   `document_chunks`, and `document_unit_reports`.
/// - Safe document deletion preserving approved flashcards and their
///   `card_source_links` snapshots (`ON DELETE SET NULL`).
class DocumentKnowledgeRepository {
  DocumentKnowledgeRepository(
    this._db,
    this._storage,
    this._pipeline, {
    LexicalSearchEngine? searchEngine,
    StructureAwareChunker? chunker,
    Uuid? uuid,
  })  : _searchEngine = searchEngine,
        _chunker = chunker,
        _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final DocumentStorageService _storage;
  final UnifiedExtractionPipeline _pipeline;
  final LexicalSearchEngine? _searchEngine;
  final StructureAwareChunker? _chunker;
  final Uuid _uuid;

  Future<DocumentImportOutcome> importAndExtractDocument({
    required String sourcePath,
    String? deckId,
    String? titleOverride,
  }) async {
    final checksum = await _storage.computeFileSha256(sourcePath);

    // Deduplicate active document by SHA-256 before copying or extracting.
    final existing = await (_db.select(_db.documents)
          ..where(
            (d) => d.checksumSha256.equals(checksum) & d.deletedAt.isNull(),
          ))
        .getSingleOrNull();
    if (existing != null) {
      return DocumentImportOutcome(
        documentId: existing.id,
        deduplicated: true,
        checksumSha256: checksum,
      );
    }

    final staged = await _storage.stageDocument(
      sourcePath: sourcePath,
      precomputedSha256: checksum,
    );

    final UnifiedExtractionResult extraction;
    try {
      extraction = await _pipeline.extractInBackground(
        localPath: staged.localPath,
        fileExt: staged.fileExt,
        category: staged.category,
      );
    } catch (e) {
      await _storage.deleteFileIfExists(staged.localPath);
      rethrow;
    }

    final docId = _uuid.v4();
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final normalizedDeckId =
        (deckId == null || deckId.trim().isEmpty) ? null : deckId.trim();
    final title = (titleOverride != null && titleOverride.trim().isNotEmpty)
        ? titleOverride.trim()
        : p.basenameWithoutExtension(staged.originalName);

    try {
      await _db.transaction(() async {
        await _db.into(_db.documents).insert(
              DocumentsCompanion.insert(
                id: docId,
                deckId: Value(normalizedDeckId),
                title: title,
                originalName: staged.originalName,
                fileExt: staged.fileExt,
                mimeType: staged.mimeType,
                sizeBytes: staged.sizeBytes,
                checksumSha256: staged.checksumSha256,
                localPath: staged.localPath,
                extractionStatus: Value(extraction.extractionStatus),
                totalUnits: Value(extraction.totalUnits),
                extractedUnits: Value(extraction.extractedUnits),
                warningsJson: Value(
                  extraction.warnings.isEmpty
                      ? null
                      : jsonEncode(extraction.warnings),
                ),
                createdAt: nowMs,
                updatedAt: nowMs,
              ),
            );

        final sectionIdByLocalKey = <String, String>{};
        for (final sec in extraction.sections) {
          final secId = _uuid.v4();
          sectionIdByLocalKey[sec.localKey] = secId;
          final parentId = sec.parentLocalKey != null
              ? sectionIdByLocalKey[sec.parentLocalKey!]
              : null;
          await _db.into(_db.documentSections).insert(
                DocumentSectionsCompanion.insert(
                  id: secId,
                  documentId: docId,
                  parentSectionId: Value(parentId),
                  heading: sec.heading,
                  level: sec.level,
                  orderIndex: sec.orderIndex,
                  startUnit: Value(sec.startUnit),
                  endUnit: Value(sec.endUnit),
                ),
              );
        }

        final chunksToStore = _chunker != null
            ? _chunker.chunkUnits(extraction.chunks)
            : extraction.chunks;
        for (final chunk in chunksToStore) {
          final sectionId = chunk.sectionLocalKey != null
              ? sectionIdByLocalKey[chunk.sectionLocalKey!]
              : null;
          await _db.into(_db.documentChunks).insert(
                DocumentChunksCompanion.insert(
                  id: _uuid.v4(),
                  documentId: docId,
                  sectionId: Value(sectionId),
                  chunkIndex: chunk.chunkIndex,
                  contentType: chunk.contentType,
                  rawText: chunk.rawText,
                  normalizedText: chunk.normalizedText,
                  tokenCountEst: Value(chunk.tokenCountEst),
                  sourceLocatorJson: chunk.sourceLocatorJson,
                  extractionConfidence: Value(chunk.confidence),
                  needsVisualAi: Value(chunk.needsVisualAi),
                  createdAt: nowMs,
                ),
              );
        }

        for (final report in extraction.unitReports) {
          await _db.into(_db.documentUnitReports).insert(
                DocumentUnitReportsCompanion.insert(
                  id: _uuid.v4(),
                  documentId: docId,
                  unitIndex: report.unitIndex,
                  unitType: report.unitType,
                  sourceLocatorJson: report.sourceLocatorJson,
                  status: report.status.value,
                  warningCode: Value(report.warningCode),
                  errorDetail: Value(report.errorDetail),
                  isRecoverable: Value(report.isRecoverable),
                  createdAt: nowMs,
                ),
              );
        }
      });
    } catch (_) {
      await _storage.deleteFileIfExists(staged.localPath);
      rethrow;
    }

    if (_searchEngine != null) {
      await _searchEngine.indexDocument(docId);
    }

    return DocumentImportOutcome(
      documentId: docId,
      deduplicated: false,
      checksumSha256: staged.checksumSha256,
      extractionResult: extraction,
    );
  }

  /// Links an approved flashcard to its source document/chunk with immutable
  /// snapshots so deleting the document never loses citation provenance.
  Future<String> linkCardToSource({
    required String cardId,
    required String documentId,
    String? chunkId,
    required String documentTitleSnapshot,
    String? documentSha256Snapshot,
    required String sourceLocatorJson,
    required String sourceQuote,
  }) async {
    final id = _uuid.v4();
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    await _db.into(_db.cardSourceLinks).insert(
          CardSourceLinksCompanion.insert(
            id: id,
            cardId: cardId,
            documentId: Value(documentId),
            chunkId: Value(chunkId),
            documentTitleSnapshot: documentTitleSnapshot,
            documentSha256Snapshot: Value(documentSha256Snapshot),
            sourceLocatorJson: sourceLocatorJson,
            sourceQuote: sourceQuote,
            createdAt: nowMs,
          ),
        );
    return id;
  }

  /// Safely deletes a document and its disk file.
  ///
  /// Cascades `document_sections`, `document_chunks`, and `document_unit_reports`,
  /// while preserving approved `flashcards` and their `card_source_links`
  /// snapshots (`documentId` / `chunkId` set to NULL via FK `ON DELETE SET NULL`).
  Future<void> deleteDocument(String documentId) async {
    final doc = await (_db.select(_db.documents)
          ..where((d) => d.id.equals(documentId)))
        .getSingleOrNull();
    if (doc == null) return;

    if (_searchEngine != null) {
      await _searchEngine.deleteDocumentIndex(documentId);
    }
    await (_db.delete(_db.documents)..where((d) => d.id.equals(documentId)))
        .go();
    await _storage.deleteFileIfExists(doc.localPath);
  }

  Future<Document?> getDocument(String documentId) {
    return (_db.select(_db.documents)..where((d) => d.id.equals(documentId)))
        .getSingleOrNull();
  }

  /// Counts how many active conversations/sessions currently link [documentId].
  Future<int> countConversationLinks(String documentId) async {
    final rows = await (_db.select(_db.conversationDocuments)
          ..where((cd) => cd.documentId.equals(documentId)))
        .get();
    return rows.length;
  }

  /// Deletes the document & underlying file ONLY when zero conversations and
  /// zero `card_source_links` still reference it. Returns `true` if deleted.
  Future<bool> deleteDocumentIfUnreferenced(String documentId) async {
    final convLinks = await countConversationLinks(documentId);
    if (convLinks > 0) return false;
    final cardLinks = await (_db.select(_db.cardSourceLinks)
          ..where((l) => l.documentId.equals(documentId)))
        .get();
    if (cardLinks.isNotEmpty) return false;
    await deleteDocument(documentId);
    return true;
  }

  Future<List<Document>> listActiveDocuments() {
    return (_db.select(_db.documents)
          ..where((d) => d.deletedAt.isNull())
          ..orderBy([(d) => OrderingTerm.desc(d.createdAt)]))
        .get();
  }

  Future<List<DocumentSection>> getSections(String documentId) {
    return (_db.select(_db.documentSections)
          ..where((s) => s.documentId.equals(documentId))
          ..orderBy([(s) => OrderingTerm.asc(s.orderIndex)]))
        .get();
  }

  Future<List<DocumentChunk>> getChunks(String documentId) {
    return (_db.select(_db.documentChunks)
          ..where((c) => c.documentId.equals(documentId))
          ..orderBy([(c) => OrderingTerm.asc(c.chunkIndex)]))
        .get();
  }

  Future<List<DocumentUnitReport>> getUnitReports(String documentId) {
    return (_db.select(_db.documentUnitReports)
          ..where((u) => u.documentId.equals(documentId))
          ..orderBy([(u) => OrderingTerm.asc(u.unitIndex)]))
        .get();
  }

  Future<List<CardSourceLink>> getSourceLinksForCard(String cardId) {
    return (_db.select(_db.cardSourceLinks)
          ..where((l) => l.cardId.equals(cardId))
          ..orderBy([(l) => OrderingTerm.asc(l.createdAt)]))
        .get();
  }
}
