# PHASE 2 — TEST & REGRESSION REPORT

- **Date:** `2026-12-06`
- **Static Analysis (`flutter analyze --no-pub`):** **`No issues found! (ran in 7.3s)`**
- **Automated Test Suite (`flutter test --no-pub --reporter expanded`):**
  - **Pre-Phase 2 Baseline:** `67 / 67` passed.
  - **Post-Phase 2 Final Run:** **`77 / 77` passed** (`0` failed, `0` skipped — `+10` new Phase 2 unit & integration tests).

## Test Suite Breakdown
| Suite | Tests | Result | Scope |
|---|---|---|---|
| `test/unit/phase2_classical_nlp_test.dart` *(New)* | `7` | `7/7 Passed` | All 12 Classical NLP algorithms (AR, EN, Mixed), deterministic chunking, table preservation, zero pruning |
| `test/integration/phase2_coverage_search_and_jobs_test.dart` *(New)* | `3` | `3/3 Passed` | `LexicalSearchEngine` FTS5 vs Dart BM25 parity & forced fallback, `ContentCoverageAnalyzer` anomalies & non-extractable flag, `AiJobManager` idempotency/retry/crash-recovery/cancel/`clearAllLocalData` |
| `test/integration/phase1_migration_and_storage_test.dart` | `2` | `2/2 Passed` | `v2 -> v4` migration preservation, WAL, `.aac`, SHA-256 deduplication, safe delete, `clearAllLocalData` |
| `test/unit/phase1_golden_corpus_extraction_test.dart` | `13` | `13/13 Passed` | Per-format & per-language Golden Corpus (`TXT/MD`, `CSV`, `XLSX`, `DOCX`, `PPTX+Notes`, `Digital PDF`, `.png`/`.aac`) |
| Existing Baseline Suites (`fsrs5`, `google_drive`, `repositories`, `services_e2e`, `app_widget`, `motion`, `regression`, `ui_skeleton`) | `52` | `52/52 Passed` | Zero regressions across FSRS-5, Flashcards, Decks, Study, Statistics, Backup, Media, Motion, RTL/LTR, Light/Dark |

## Physical Android Verification (`SM-S928B` / `R5CWC4KJJ2F`)
- Debug APK built (`33.3s`) and installed (`Performing Streamed Install -> Success`).
- Live `v3 -> v4` migration succeeded: `app_db_user_version = 4`, `app_db_journal_mode = "wal"`, `app_db_fk_violations = 0`, `app_db_active_decks = 1`, `app_db_active_cards = 2` (`0%` user data loss).
- Live Android `FTS5` vs `DartBm25TableLexicalEngine` parity verified (`fts5_bm25_parity_match: true`).
