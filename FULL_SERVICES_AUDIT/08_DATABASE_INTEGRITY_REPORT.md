# 08 — Database & Storage Integrity Report (Phase 10)

- **Engine:** SQLite via Drift (`NativeDatabase.createInBackground` -> `flashcard_quiz_app.sqlite`)
- **Schema Version:** `2` (`AppDatabase.schemaVersion`)
- **Foreign Keys:** Enforced via `await customStatement('PRAGMA foreign_keys = ON');` in `MigrationStrategy.beforeOpen`.

## Table & Integrity Audit (`lib/core/database/tables.dart`)

| Table | Primary Key | Foreign Keys / Referential Actions | Indexes | Status |
|---|---|---|---|---|
| `decks` | `id` | Soft delete (`deletedAt`), conflict payload column added in v2 | `idx_flashcards_deck_deleted` queries `(deck_id, deleted_at)` | **PASS** |
| `flashcards` | `id` | `deckId -> Decks.id` (`onDelete: KeyAction.setNull`) | `idx_flashcards_deck_deleted`, `idx_flashcards_updated` | **PASS** |
| `card_media` | `id` | `cardId -> Flashcards.id` (`onDelete: KeyAction.cascade`) | Soft-delete + file deletion on disk | **PASS** |
| `fsrs_states` | `cardId` | `cardId -> Flashcards.id` (`onDelete: KeyAction.cascade`) | `idx_fsrs_due` on `(due_at, state)` | **PASS** |
| `review_logs` | `id` | `cardId -> Flashcards.id` (`cascade`), `sessionId -> StudySessions.id` (`setNull`) | `idx_review_logs_card_reviewed` | **PASS** |
| `study_sessions` | `id` | `deckId -> Decks.id` (`onDelete: KeyAction.setNull`) | N/A | **PASS** |
| `user_preferences` | `key` | Standalone key-value table (`CANDIDATE-5` audit finding) | Unused by active code; retained strictly for backwards v2 schema compatibility | **DOCUMENTED (`CANDIDATE-5`)** |
| `sync_outbox` | `id` | Standalone transactional outbox | `idx_outbox_status_retry` | **PASS** |
| `sync_cursors` | `streamName` | Standalone cursor table | N/A | **PASS** |
| `backup_records` | `id` | Audit log of JSON/ZIP exports & imports | N/A | **PASS** |

## `CANDIDATE-5` Investigation Conclusion (`UserPreferences` vs `SharedPreferences`)
- Checked all references in `mobile/lib/` and `mobile/test/`: `UserPreferences` appears ONLY in generated `app_database.g.dart` and `tables.dart`. Active app settings (`locale`, `themeMode`, `desiredRetention`, `maximumIntervalDays`) live in `SharedPreferences` via `SettingsRepository`.
- **Decision:** Intentional lightweight separation — avoids coupling UI theme/language switches to SQLite backup files and preserves `schemaVersion = 2` compatibility without destructive DDL changes.

## Transaction & Restart Persistence Verification
- **Atomic Writes:** `createFlashcard`, `updateFlashcard`, `deleteFlashcard`, `createDeck`, `updateDeck`, `deleteDeck`, `recordReview`, `importFromFile` (`_applyValidatedImport`), and `clearAllLocalData` all execute inside `_db.transaction(...)`.
- **Reopen Persistence:** Verified with real file-backed SQLite reopen in `services_e2e_audit_test.dart` AND process kill (`am force-stop`) on `R5CWC4KJJ2F`.
- **Corrupt DB Handling:** Drift opens native SQLite with standard migration; if DB corruption happens externally, `repositories` propagate exceptions cleanly to UI Error+Retry (`StatisticsTab`, `DeckDetailScreen`, and newly fixed `StudySessionScreen` `SVC-002`).
