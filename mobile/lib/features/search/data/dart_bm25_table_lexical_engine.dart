import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../nlp/domain/tokenizer.dart';
import 'lexical_search_engine.dart';

/// Portable Okapi BM25 lexical search engine built strictly on standard SQLite
/// tables (`lexical_terms`, `lexical_postings`, `lexical_doc_lengths`).
///
/// Requires ZERO virtual-table extensions and serves as the deterministic
/// fallback whenever SQLite FTS5 is unavailable or disabled.
class DartBm25TableLexicalEngine implements LexicalSearchEngine {
  DartBm25TableLexicalEngine(
    this._db, {
    BilingualTokenizer? tokenizer,
    this.k1 = 1.2,
    this.b = 0.75,
  }) : _tokenizer = tokenizer ?? const BilingualTokenizer();

  final AppDatabase _db;
  final BilingualTokenizer _tokenizer;
  final double k1;
  final double b;

  @override
  String get engineName => 'dart_bm25_table';

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<void> indexDocument(String documentId) async {
    final chunks = await (_db.select(_db.documentChunks)
          ..where((c) => c.documentId.equals(documentId))
          ..orderBy([(c) => OrderingTerm.asc(c.chunkIndex)]))
        .get();

    await _db.transaction(() async {
      await _deleteDocRowsInTx(documentId);

      final touchedTerms = <String>{};
      for (final chunk in chunks) {
        if (chunk.extractionConfidence < 0.45) continue;
        final tokens = _tokenizer.tokenize(
          chunk.rawText,
          removeStopwords: false,
          minLength: 1,
        );
        if (tokens.isEmpty) continue;

        await _db.into(_db.lexicalDocLengths).insert(
              LexicalDocLengthsCompanion.insert(
                chunkId: chunk.id,
                documentId: documentId,
                tokenLen: tokens.length,
              ),
              mode: InsertMode.insertOrReplace,
            );

        final tfMap = <String, int>{};
        for (final t in tokens) {
          tfMap[t] = (tfMap[t] ?? 0) + 1;
        }

        for (final entry in tfMap.entries) {
          final term = entry.key;
          touchedTerms.add(term);
          final termId = await _getOrCreateTermId(term);
          await _db.into(_db.lexicalPostings).insert(
                LexicalPostingsCompanion.insert(
                  termId: termId,
                  chunkId: chunk.id,
                  documentId: documentId,
                  tf: entry.value,
                ),
                mode: InsertMode.insertOrReplace,
              );
        }
      }

      if (touchedTerms.isNotEmpty) {
        await _recomputeDfForTerms(touchedTerms);
      }
    });
  }

  @override
  Future<void> deleteDocumentIndex(String documentId) async {
    await _db.transaction(() async {
      await _deleteDocRowsInTx(documentId);
    });
  }

  Future<void> _deleteDocRowsInTx(String documentId) async {
    final oldTermIds = await _db.customSelect(
      'SELECT DISTINCT term_id FROM lexical_postings WHERE document_id = ?',
      variables: [Variable.withString(documentId)],
    ).get();

    await (_db.delete(_db.lexicalPostings)
          ..where((p) => p.documentId.equals(documentId)))
        .go();
    await (_db.delete(_db.lexicalDocLengths)
          ..where((d) => d.documentId.equals(documentId)))
        .go();

    for (final row in oldTermIds) {
      final tid = row.read<int>('term_id');
      await _db.customStatement(
        'UPDATE lexical_terms '
        'SET df = (SELECT COUNT(*) FROM lexical_postings WHERE term_id = ?) '
        'WHERE term_id = ?',
        [tid, tid],
      );
    }
    await _db.customStatement('DELETE FROM lexical_terms WHERE df <= 0');
  }

  Future<int> _getOrCreateTermId(String term) async {
    final existing = await (_db.select(_db.lexicalTerms)
          ..where((t) => t.term.equals(term)))
        .getSingleOrNull();
    if (existing != null) return existing.termId;
    return _db.into(_db.lexicalTerms).insert(
          LexicalTermsCompanion.insert(term: term, df: const Value(0)),
        );
  }

  Future<void> _recomputeDfForTerms(Set<String> terms) async {
    for (final term in terms) {
      await _db.customStatement(
        'UPDATE lexical_terms '
        'SET df = (SELECT COUNT(*) FROM lexical_postings p WHERE p.term_id = lexical_terms.term_id) '
        'WHERE term = ?',
        [term],
      );
    }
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
    final qTokens = _tokenizer
        .tokenize(query, removeStopwords: false, minLength: 1)
        .toSet()
        .toList();
    if (qTokens.isEmpty) return const [];

    final statsRow = await _db.customSelect(
      'SELECT COUNT(*) AS n, COALESCE(AVG(token_len), 1.0) AS avgdl FROM lexical_doc_lengths',
    ).getSingle();
    final totalDocs = statsRow.read<int>('n');
    if (totalDocs == 0) return const [];
    final avgdl = math.max(1.0, statsRow.read<double>('avgdl'));

    final termPh = List.filled(qTokens.length, '?').join(',');
    final vars = <Variable<Object>>[
      for (final t in qTokens) Variable.withString(t),
    ];
    var docFilterSql = '';
    if (documentIds != null && documentIds.isNotEmpty) {
      final docPh = List.filled(documentIds.length, '?').join(',');
      docFilterSql = ' AND p.document_id IN ($docPh)';
      for (final id in documentIds) {
        vars.add(Variable.withString(id));
      }
    }

    final rows = await _db.customSelect(
      '''
      SELECT
        p.chunk_id,
        p.document_id,
        p.tf,
        t.df,
        d.token_len,
        c.raw_text,
        c.source_locator_json
      FROM lexical_postings p
      JOIN lexical_terms t ON t.term_id = p.term_id
      JOIN lexical_doc_lengths d ON d.chunk_id = p.chunk_id
      JOIN document_chunks c ON c.id = p.chunk_id
      WHERE t.term IN ($termPh)$docFilterSql
      ''',
      variables: vars,
    ).get();

    final scores = <String, double>{};
    final meta = <String, (String, String, String)>{};

    for (final r in rows) {
      final chunkId = r.read<String>('chunk_id');
      final docId = r.read<String>('document_id');
      final tf = r.read<int>('tf').toDouble();
      final df = r.read<int>('df').toDouble();
      final dl = r.read<int>('token_len').toDouble();

      final idf = math.log(((totalDocs - df + 0.5) / (df + 0.5)) + 1.0);
      final denom = tf + k1 * (1.0 - b + b * (dl / avgdl));
      final bm25 = idf * ((tf * (k1 + 1.0)) / denom);

      scores[chunkId] = (scores[chunkId] ?? 0.0) + bm25;
      meta.putIfAbsent(
        chunkId,
        () => (
          docId,
          r.read<String>('raw_text'),
          r.read<String>('source_locator_json'),
        ),
      );
    }

    final ranked = scores.entries.toList()
      ..sort((a, b) {
        final cmp = b.value.compareTo(a.value);
        return cmp != 0 ? cmp : a.key.compareTo(b.key);
      });

    return ranked.take(limit).map((e) {
      final (docId, rawText, locatorJson) = meta[e.key]!;
      return LexicalSearchHit(
        documentId: docId,
        chunkId: e.key,
        score: e.value,
        snippet: _makeSnippet(rawText),
        sourceLocator: _decodeLocator(locatorJson),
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
