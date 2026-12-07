# Source Isolation Root-Cause Audit Report

**Audit Date:** 2026-12-07  
**Project:** `E:\Flashcard Quiz App`  
**Audit Scope:** Full read-only source-isolation audit across Storage, Knowledge Base, AI Chat, Study Assistant, Generator, FTS5, BM25, Local Vector Store, and Hybrid RAG. **Zero code or database changes were made.**

---

## Executive Summary — Why Documents Leak Across Conversations

Cross-conversation source leakage is caused by **six interlocking defects** spanning the UI, Repository, Schema, and Retrieval layers. Even if only one layer were patched, the remaining layers would still leak documents globally.

---

## Current Relationship Diagram (As-Is)

```mermaid
erDiagram
    DOCUMENTS ||--o{ DOCUMENT_SECTIONS : contains
    DOCUMENTS ||--o{ DOCUMENT_CHUNKS : contains
    DOCUMENT_CHUNKS ||--o{ CHUNK_EMBEDDINGS : embeds
    DOCUMENTS ||--o{ CARD_SOURCE_LINKS : cites
    CHAT_CONVERSATIONS ||--o{ CHAT_MESSAGES : contains
    CHAT_CONVERSATIONS }o..o{ DOCUMENTS : "selected_document_ids_json (NO FK, auto-filled globally!)"
```

> **Key Structural Flaw:** `chat_conversations` stores a raw JSON array (`selected_document_ids_json`) with **no foreign keys**, **no join table**, and **no session table for Study Assistant**. Meanwhile, UI screens repeatedly overwrite that JSON array with `listActiveDocuments()`, and all 4 retrieval engines treat an empty `documentIds` set as "search ALL documents globally."

---

## Root Causes with Exact Code Evidence

### RC-1: New Chats Automatically Attach Every Global Document
- **File:** `mobile/lib/features/ai_chat/presentation/ai_chat_tab.dart:40-50`
- **Evidence:**
  ```dart
  final docs = await docRepo.listActiveDocuments();
  final id = await chatRepo.createConversation(
    ...,
    selectedDocumentIds: docs.map((d) => d.id).toList(),
  );
  ```
- **Effect:** Every newly created conversation immediately inherits all documents ever uploaded in any other conversation, Study Assistant, or Generator.

### RC-2: Opening Any Empty Conversation Silently Auto-Links All Global Documents
- **File:** `mobile/lib/features/ai_chat/presentation/ai_chat_conversation_screen.dart:54-66`
- **Evidence:**
  ```dart
  final docs = await docRepo.listActiveDocuments();
  if (_activeDocIds.isEmpty && docs.isNotEmpty) {
    _activeDocIds = docs.map((d) => d.id).toList();
    await chatRepo.updateSelectedDocuments(widget.conversation.id, _activeDocIds);
  }
  ```
- **Effect:** Even if a conversation is created with `selectedDocumentIds: []`, opening it immediately attaches every active document in the global database and persists that link to SQLite.

### RC-3: Uploading a File Inside Conversation B Pulls in Conversation A's Documents
- **File:** `mobile/lib/features/ai_chat/presentation/ai_chat_conversation_screen.dart:238-255` & `mobile/lib/features/knowledge_base/presentation/document_import_actions.dart:37-95`
- **Evidence:** `DocumentImportActions.pickAndImportFile()` returns `Future<bool>` instead of the newly imported `documentId`. Because the screen doesn't know which document was just uploaded, it calls `listActiveDocuments()` and overwrites `_activeDocIds` with **every** document in the database.

### RC-4: Empty `documentIds` Silently Triggers Global Search Across All 4 Retrieval Engines
- **Files & Lines:**
  - `mobile/lib/features/search/data/sqlite_fts5_lexical_engine.dart:103` → `if (documentIds != null && documentIds.isNotEmpty)`
  - `mobile/lib/features/search/data/dart_bm25_table_lexical_engine.dart:166` → `if (documentIds != null && documentIds.isNotEmpty)`
  - `mobile/lib/features/rag/data/local_vector_store_service.dart:327` → `if (documentIds != null && documentIds.isNotEmpty)`
  - `mobile/lib/features/rag/data/hybrid_rag_engine.dart:176-188, 247-250, 442-443` → passes `documentIds` without short-circuiting when `documentIds.isEmpty`!
- **Effect:** Whenever a scoped conversation has `0` documents (`documentIds = <String>{}`), **FTS5, BM25, Vector Search, and `HybridRagEngine.retrieve()` / `answerGrounded()` all drop the `WHERE document_id IN (...)` filter and search EVERY document in SQLite!** (Only `answerConversational()` happened to check `hasScopedDocs`.)

### RC-5: Study Assistant Has Zero Session Isolation
- **File:** `mobile/lib/features/study_assistant/presentation/ai_study_assistant_tab.dart:60, 210, 248`
- **Evidence:** `AiStudyAssistantTab` has no session entity; every build queries `docRepo.listActiveDocuments()` globally and passes all document IDs (`docIds`) to every Study Assistant call (`explain`, `simplify`, `answer`, `compare`, `summarize`).
- **Effect:** Study Assistant automatically mixes documents uploaded in AI Chat and AI Generator, and has no per-session source add/remove controls.

### RC-6: No Reference Counting on Document / Conversation Deletion
- **Files:** `mobile/lib/features/ai_chat/data/ai_chat_repository.dart:133-137`, `mobile/lib/features/knowledge_base/data/document_knowledge_repository.dart`
- **Evidence:** `deleteConversation()` deletes only the `chat_conversations` row; removing a document from a conversation is not supported in UI; deleting a document from the Knowledge Base soft-deletes it globally without checking whether other conversations still reference it.

---

## Audit Checklist Answers (Part 1 Questions 1–8)
1. **`conversation_id` creation:** Generated via `Uuid().v4()` in `AiChatRepository.createConversation()`.
2. **`document_id` binding:** Denormalized JSON array `chat_conversations.selected_document_ids_json` (no FK, no join table).
3. **Direct relation vs global retrieval:** Both broken — UI copies global `listActiveDocuments()` into the JSON array, AND retrieval engines fall back to global search on empty sets.
4. **FTS5 scope respect:** **NO** when `documentIds` is empty (`[]`); **YES** only when non-empty.
5. **Vector Search scope respect:** **NO** when `documentIds` is empty (`{}`); **YES** only when non-empty.
6. **Hybrid RAG mixing:** **YES** — mixes conversations via RC-1/RC-2/RC-3/RC-4.
7. **Message history separation:** **YES** — `chat_messages` is properly isolated by `conversation_id` FK (`ON DELETE CASCADE`).
8. **Deletion cross-impact:** Global document delete affects all conversations; conversation delete leaves orphaned references/files uncounted.
