# Source Isolation Data Model & Migration Impact Assessment

**Current `AppDatabase.schemaVersion`:** `6` (`mobile/lib/core/database/app_database.dart:55`)  
**Proposed `schemaVersion`:** `7` (**Migration Required: YES — additive, zero-loss, backward-compatible**)

---

## 1. Proposed Relational Table: `conversation_documents`

```sql
CREATE TABLE IF NOT EXISTS conversation_documents (
  conversation_id TEXT NOT NULL REFERENCES chat_conversations(id) ON DELETE CASCADE,
  document_id     TEXT NOT NULL REFERENCES documents(id) ON DELETE CASCADE,
  link_source     TEXT NOT NULL DEFAULT 'uploaded', -- 'uploaded' | 'explicit_share' | 'migrated'
  added_at        INTEGER NOT NULL,
  PRIMARY KEY (conversation_id, document_id)
);

CREATE INDEX IF NOT EXISTS idx_conv_docs_document
  ON conversation_documents (document_id);
```

### Optional Scope Extension for Study Assistant Sessions
- Study Assistant can reuse the exact same `chat_conversations` + `conversation_documents` infrastructure with a `session_type` column (`'chat'` | `'study_assistant'`, default `'chat'`) on `chat_conversations` — **ZERO new duplicate tables**, full persistence, full per-session source isolation, and full conversation continuity!
- Alternatively, `study_sessions` + `study_session_documents` could be added, but adding `session_type TEXT NOT NULL DEFAULT 'chat'` to `chat_conversations` is far cleaner, keeps FSRS-5 and Flashcards untouched, and lets both Chat and Study Assistant share one battle-tested isolation & reference-counting engine.

---

## 2. Target Relationship Diagram

```mermaid
erDiagram
    CHAT_CONVERSATIONS ||--o{ CHAT_MESSAGES : contains
    CHAT_CONVERSATIONS ||--o{ CONVERSATION_DOCUMENTS : scopes
    DOCUMENTS ||--o{ CONVERSATION_DOCUMENTS : linked_to
    DOCUMENTS ||--o{ DOCUMENT_SECTIONS : contains
    DOCUMENTS ||--o{ DOCUMENT_CHUNKS : contains
    DOCUMENT_CHUNKS ||--o{ CHUNK_EMBEDDINGS : embeds
    DOCUMENTS ||--o{ CARD_SOURCE_LINKS : cites
```

---

## 3. Deletion & Reference-Counting Policy
1. **Remove source from a conversation:** Deletes ONLY `(conversation_id, document_id)` from `conversation_documents`. Other conversations and `card_source_links` are untouched.
2. **Delete a conversation:** `ON DELETE CASCADE` removes its `chat_messages` and its rows in `conversation_documents`. The `documents` row and physical file remain intact if referenced by any other `conversation_documents` row, any `card_source_links` row, or the Generator Library.
3. **Explicit source sharing:** Adding an existing document from the library to another conversation inserts a new `(target_conversation_id, document_id, link_source='explicit_share', added_at)` row ONLY upon explicit user action.
4. **Physical file cleanup:** `DocumentStorageService` only deletes the underlying file when `COUNT(conversation_documents) == 0` AND `COUNT(card_source_links) == 0` AND user explicitly deletes the document from the Knowledge Base.

---

## 4. Migration v6 → v7 Risk & Data Preservation Plan

### Risks
- Existing users on `v6` have conversations with `selected_document_ids_json` (which may contain stale or deleted `document_id`s).
- Failing to keep `selected_document_ids_json` readable during transition could break existing tests or rollback paths.
- Foreign key violations during backfill if a JSON ID points to a deleted document.

### Zero-Loss Migration Strategy
1. **Additive only:** Keep `chat_conversations.selected_document_ids_json` column intact (do NOT drop columns); add `session_type TEXT NOT NULL DEFAULT 'chat'` and create `conversation_documents`.
2. **Safe Backfill:** Inside `onUpgrade(m, from, to)` when `from < 7`:
   - Parse each existing `chat_conversations.selected_document_ids_json`.
   - Insert into `conversation_documents` ONLY for `document_id`s that currently exist in `documents WHERE deleted_at IS NULL` (`INSERT OR IGNORE`), tagged with `link_source = 'migrated'`.
3. **Zero impact on Flashcards / Decks / FSRS-5 / ReviewLogs:** Those tables are not touched in any way.
4. **Verification:** Run `PRAGMA foreign_key_check` and `PRAGMA integrity_check` in a dedicated `v6 -> v7` migration test preserving 100% of existing cards, decks, FSRS states, and chat history.
