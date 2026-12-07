# PHASE 2 — LEXICAL SEARCH ENGINE VERIFICATION (`FTS5` + `DartBm25TableLexicalEngine`)

- **Implementations:**
  - [`lexical_search_engine.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/search/data/lexical_search_engine.dart)
  - [`sqlite_fts5_lexical_engine.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/search/data/sqlite_fts5_lexical_engine.dart)
  - [`dart_bm25_table_lexical_engine.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/search/data/dart_bm25_table_lexical_engine.dart)
  - [`adaptive_lexical_search_engine.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/search/data/adaptive_lexical_search_engine.dart)

## 1. Automated Integration Parity (Windows Dev/Test Runtime)
Verified in `phase2_coverage_search_and_jobs_test.dart`:
- Queries tested: `'المفتاح الاساسي'` (Arabic normalized Hamza/Tashkeel), `'Foreign Key المرجعي'` (Mixed AR+EN), `'FSRS-5 retrievability'` (English technical token).
- **`SqliteFts5LexicalEngine` vs `DartBm25TableLexicalEngine`:** `100%` Top-1 `chunkId` & `documentId` parity across all queries, with non-empty `sourceLocator` in every hit.
- Forced fallback (`AdaptiveLexicalSearchEngine(db, forceFallback: true)`): deterministically routes to `dart_bm25_table` and returns identical document & chunk hits.
- Document deletion cleanly removes hits from both FTS5 and BM25 tables while preserving other documents.

## 2. Physical Android Runtime Verification (`SM-S928B` / `R5CWC4KJJ2F`)
Executed live on **Android `SQLite 3.52.0`** via `ext.flashcard.verifySqliteRuntime` on an isolated temp `AppDatabase` (`dualIndexForParity: true`) without touching user data:

```json
{
  "platform": "android",
  "sqlite_version": "3.52.0",
  "enable_fts5": 1,
  "fts5_ar_hits": 3,
  "bm25_ar_hits": 3,
  "fts5_mix_hits": 2,
  "bm25_mix_hits": 2,
  "fts5_bm25_parity_match": true,
  "fts5_top_locator": {"line_start": 3, "line_end": 3},
  "bm25_top_locator": {"line_start": 3, "line_end": 3},
  "temp_file_wal_mode": "wal"
}
```
- **Verdict:** **VERIFIED LIVE ON PHYSICAL ANDROID (`SM-S928B`)** — Both `SqliteFts5LexicalEngine` and `DartBm25TableLexicalEngine` match identically on Arabic and Mixed AR+EN queries with valid `sourceLocator` payloads.
