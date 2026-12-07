import '../../../core/database/app_database.dart';
import 'dart_bm25_table_lexical_engine.dart';
import 'lexical_search_engine.dart';
import 'sqlite_fts5_lexical_engine.dart';

/// Deterministic lexical search coordinator preferring SQLite FTS5 when
/// compiled in, and transparently falling back to [DartBm25TableLexicalEngine].
///
/// Indexes both engines when [dualIndexForParity] is enabled, or only the
/// active engine for lightweight production storage.
class AdaptiveLexicalSearchEngine implements LexicalSearchEngine {
  AdaptiveLexicalSearchEngine(
    AppDatabase db, {
    this.forceFallback = false,
    this.dualIndexForParity = false,
  })  : fts5Engine = SqliteFts5LexicalEngine(db),
        fallbackEngine = DartBm25TableLexicalEngine(db);

  final SqliteFts5LexicalEngine fts5Engine;
  final DartBm25TableLexicalEngine fallbackEngine;
  final bool forceFallback;
  final bool dualIndexForParity;

  LexicalSearchEngine? _resolved;

  Future<LexicalSearchEngine> resolveEngine() async {
    if (_resolved != null) return _resolved!;
    if (!forceFallback && await fts5Engine.isAvailable()) {
      _resolved = fts5Engine;
    } else {
      _resolved = fallbackEngine;
    }
    return _resolved!;
  }

  @override
  String get engineName =>
      _resolved?.engineName ??
      (forceFallback ? fallbackEngine.engineName : fts5Engine.engineName);

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<void> indexDocument(String documentId) async {
    final active = await resolveEngine();
    await active.indexDocument(documentId);
    if (dualIndexForParity && active != fallbackEngine) {
      await fallbackEngine.indexDocument(documentId);
    }
  }

  @override
  Future<void> deleteDocumentIndex(String documentId) async {
    final active = await resolveEngine();
    await active.deleteDocumentIndex(documentId);
    if (dualIndexForParity && active != fallbackEngine) {
      await fallbackEngine.deleteDocumentIndex(documentId);
    }
  }

  @override
  Future<List<LexicalSearchHit>> search(
    String query, {
    List<String>? documentIds,
    int limit = 20,
  }) async {
    final active = await resolveEngine();
    return active.search(query, documentIds: documentIds, limit: limit);
  }
}
