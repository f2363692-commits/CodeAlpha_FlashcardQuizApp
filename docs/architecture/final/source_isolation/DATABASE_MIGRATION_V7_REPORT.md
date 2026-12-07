# Database Migration v6 → v7 Report

**Date:** 2026-12-07  
**File:** `mobile/lib/core/database/app_database.dart` (`schemaVersion: 6 -> 7`) & `mobile/lib/core/database/tables.dart`

---

## 1. Schema Additions
1. Added `session_type TEXT NOT NULL DEFAULT 'chat'` to `chat_conversations`.
2. Added `conversation_documents`:
   - `conversation_id TEXT NOT NULL REFERENCES chat_conversations(id) ON DELETE CASCADE`
   - `document_id TEXT NOT NULL REFERENCES documents(id) ON DELETE CASCADE`
   - `link_source TEXT NOT NULL DEFAULT 'uploaded'`
   - `added_at INTEGER NOT NULL`
   - `PRIMARY KEY (conversation_id, document_id)`
3. Added indexes:
   - `idx_conv_docs_document` on `conversation_documents(document_id)`
   - `idx_chat_conversations_type_updated` on `chat_conversations(session_type, updated_at)`

---

## 2. Strict Migration Safeguards Followed
1. **Zero Data Deletion / Re-creation:** No existing `documents`, `flashcards`, `decks`, `fsrs_states`, `review_logs`, `chat_conversations`, or `chat_messages` rows are deleted or recreated.
2. **FSRS-5 & ReviewLogs Untouched:** Zero columns or rows touched.
3. **No Polluted JSON Blind Migration:** Does **not** copy legacy `chat_conversations.selected_document_ids_json` (which could be polluted by the old global auto-linking bug).
4. **Evidence-Only Backfill (`migrated_citation`):** Queries `chat_messages` for non-empty `citations_json` and inserts into `conversation_documents` **only** `(conversation_id, document_id)` pairs that actually have verified message citations in that conversation AND still exist in `documents WHERE deleted_at IS NULL`. Unproven legacy conversations remain safely empty (`0` sources) instead of guessing.

---

## 3. Real SQLite Migration Test Verification
Executed in `test/integration/source_isolation_and_migration_v7_test.dart`:
- Seeded a genuine on-disk `user_version = 6` SQLite file with protected Deck/Flashcard/FSRS state, a polluted legacy conversation (`selected_document_ids_json = '["doc-1","doc-2"]'`, 0 citations), and a cited legacy conversation (citation to `doc-1` only).
- Upgraded to `v7`:
  - Decks, Flashcards, FSRS states: **100% preserved**.
  - Polluted conversation links: **`0` (empty — zero false inheritance)**.
  - Cited conversation links: **`[doc-1]` only (`linkSource = 'migrated_citation'`, zero `doc-2` leakage)**.
  - `PRAGMA foreign_key_check`: **0 violations**.
  - `PRAGMA integrity_check`: **`ok`**.
  - `PRAGMA journal_mode = WAL`: **enabled**.
