class LexicalSearchHit {
  const LexicalSearchHit({
    required this.documentId,
    required this.chunkId,
    required this.score,
    required this.snippet,
    required this.sourceLocator,
    required this.engineUsed,
  });

  final String documentId;
  final String chunkId;
  final double score;
  final String snippet;
  final Map<String, Object?> sourceLocator;

  /// `'sqlite_fts5'` | `'dart_bm25_table'`
  final String engineUsed;
}

/// Common portable interface for lexical document search (BM25).
///
/// Implemented by [SqliteFts5LexicalEngine] (preferred when SQLite FTS5 is
/// compiled in) and [DartBm25TableLexicalEngine] (portable fallback using
/// standard SQLite tables).
abstract interface class LexicalSearchEngine {
  String get engineName;

  Future<bool> isAvailable();

  Future<void> indexDocument(String documentId);

  Future<void> deleteDocumentIndex(String documentId);

  Future<List<LexicalSearchHit>> search(
    String query, {
    List<String>? documentIds,
    int limit = 20,
  });
}
