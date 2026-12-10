import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../nlp/domain/text_preprocessor.dart';
import 'lexical_search_engine.dart';

/// Preferred SQLite FTS5 lexical search engine using `bm25()`.
///
/// Stores `TextPreprocessor.normalizeForSearch(chunk.rawText)` inside
/// `document_chunks_fts` so Arabic diacritics, Alef/Hamza variants, and Latin
/// casing match cleanly while `document_chunks.raw_text` stays 100% untouched.
class SqliteFts5LexicalEngine implements LexicalSearchEngine {
  SqliteFts5LexicalEngine(
    this._db, {
    TextPreprocessor? preprocessor,
  }) : _preprocessor = preprocessor ?? const TextPreprocessor();

  final AppDatabase _db;
  final TextPreprocessor _preprocessor;
  bool _ftsInitialized = false;

  @override
  String get engineName => 'sqlite_fts5';

  @override
  Future<bool> isAvailable() async {
    try {
      final row = await _db
          .customSelect("SELECT sqlite_compileoption_used('ENABLE_FTS5') AS opt")
          .getSingle();
      return row.read<int>('opt') == 1;
    } catch (_) {
      return false;
    }
  }

  Future<void> _ensureTable() async {
    if (_ftsInitialized) return;
    await _db.customStatement(
      'CREATE VIRTUAL TABLE IF NOT EXISTS document_chunks_fts '
      'USING fts5(chunk_id UNINDEXED, document_id UNINDEXED, normalized_text)',
    );
    _ftsInitialized = true;
  }

  @override
  Future<void> indexDocument(String documentId) async {
    await _ensureTable();
    final chunks = await (_db.select(_db.documentChunks)
          ..where((c) => c.documentId.equals(documentId))
          ..orderBy([(c) => OrderingTerm.asc(c.chunkIndex)]))
        .get();

    await _db.transaction(() async {
      await _db.customStatement(
        'DELETE FROM document_chunks_fts WHERE document_id = ?',
        [documentId],
      );
      for (final chunk in chunks) {
        if (chunk.extractionConfidence < 0.45) continue;
        final searchable = _preprocessor.normalizeForSearch(chunk.rawText);
        if (searchable.isEmpty) continue;
        await _db.customStatement(
          'INSERT INTO document_chunks_fts(chunk_id, document_id, normalized_text) '
          'VALUES (?, ?, ?)',
          [chunk.id, documentId, searchable],
        );
      }
    });
  }

  @override
  Future<void> deleteDocumentIndex(String documentId) async {
    if (!await isAvailable()) return;
    await _ensureTable();
    await _db.customStatement(
      'DELETE FROM document_chunks_fts WHERE document_id = ?',
      [documentId],
    );
  }

  @override
  Future<List<LexicalSearchHit>> search(
    String query, {
    List<String>? documentIds,
    int limit = 20,
  }) async {
    // Strict source isolation: an explicit empty scope MUST return zero hits
    // and NEVER fall back to global document search.
    if (documentIds != null && documentIds.isEmpty) return const [];
    await _ensureTable();
    final norm = _preprocessor.normalizeForSearch(query);
    final tokens = norm
        .split(' ')
        .map((t) => t.replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF]'), ''))
        .where((t) => t.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return const [];

    // Quote each token so hyphens/operators never cause FTS5 syntax errors.
    final ftsQuery = tokens.map((t) => '"$t"').join(' OR ');

    final vars = <Variable<Object>>[Variable.withString(ftsQuery)];
    var docFilterSql = '';
    if (documentIds != null && documentIds.isNotEmpty) {
      final ph = List.filled(documentIds.length, '?').join(',');
      docFilterSql = ' AND f.document_id IN ($ph)';
      for (final id in documentIds) {
        vars.add(Variable.withString(id));
      }
    }
    vars.add(Variable.withInt(limit));

    final rows = await _db.customSelect(
      '''
      SELECT
        f.chunk_id,
        f.document_id,
        bm25(document_chunks_fts) AS raw_bm25,
        c.raw_text,
        c.source_locator_json
      FROM document_chunks_fts f
      JOIN document_chunks c ON c.id = f.chunk_id
      WHERE document_chunks_fts MATCH ?$docFilterSql
      ORDER BY raw_bm25 ASC, f.chunk_id ASC
      LIMIT ?
      ''',
      variables: vars,
    ).get();

    return rows.map((r) {
      final rawText = r.read<String>('raw_text');
      final rawBm25 = r.read<double>('raw_bm25');
      // SQLite bm25() is negative (more negative = better match); invert to positive.
      final positiveScore = -rawBm25;
      final locator = _decodeLocator(r.read<String>('source_locator_json'));
      return LexicalSearchHit(
        documentId: r.read<String>('document_id'),
        chunkId: r.read<String>('chunk_id'),
        score: positiveScore,
        snippet: _makeSnippet(rawText),
        sourceLocator: locator,
        engineUsed: engineName,
      );
    }).toList();
  }

  Map<String, Object?> _decodeLocator(String jsonStr) {
    try {
      final decoded = jsonDecode(jsonStr);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return const {};
  }

  String _makeSnippet(String raw) {
    final clean = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    return clean.length <= 180 ? clean : '${clean.substring(0, 177)}...';
  }
}
