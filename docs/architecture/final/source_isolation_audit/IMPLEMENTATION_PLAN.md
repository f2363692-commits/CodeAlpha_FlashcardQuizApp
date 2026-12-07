# Implementation Plan — Source Isolation & Modern Chat / Study Assistant UX

**Status:** **PROPOSED PLAN — AWAITING OWNER APPROVAL** (Zero changes made yet)

---

## Phase 1: Database Migration (v6 → v7) & Relational Source Isolation
1. **Files:** `mobile/lib/core/database/app_database.dart`, regenerate `app_database.g.dart` (via `build_runner`).
2. Add `sessionType` column (`text().withDefault(const Constant('chat'))()`) to `ChatConversations`.
3. Add `ConversationDocuments` table with composite PK `(conversationId, documentId)`, `linkSource`, `addedAt`, and `ON DELETE CASCADE` on both FKs.
4. Implement safe `v6 -> v7` migration with zero-loss backfill from `selected_document_ids_json` (filtering only existing active documents) + `PRAGMA foreign_key_check`.
5. **Protected (Untouched):** `Decks`, `Flashcards`, `FsrsStates`, `ReviewLogs`, `CardSourceLinks`, `Documents`, `DocumentChunks`, `ChunkEmbeddings`.

## Phase 2: Strict Retrieval Isolation Across All 7 Levels
1. **Files:**
   - `mobile/lib/features/search/data/sqlite_fts5_lexical_engine.dart`
   - `mobile/lib/features/search/data/dart_bm25_table_lexical_engine.dart`
   - `mobile/lib/features/search/data/adaptive_lexical_search_engine.dart`
   - `mobile/lib/features/rag/data/local_vector_store_service.dart`
   - `mobile/lib/features/rag/data/hybrid_rag_engine.dart`
2. **Strict Rule:** When `documentIds != null && documentIds.isEmpty`, IMMEDIATELY return `const []` (ZERO global fallback!). Only `documentIds == null` (explicitly un-scoped admin/library search) may search globally — and Chat/Study Assistant will ALWAYS pass a non-null `Set<String>` (empty set when 0 sources are attached).
3. Enforce scope verification inside: (1) FTS5, (2) BM25, (3) Vector Search, (4) Hybrid RAG `retrieve()` & `_arabicAndOverviewFallback()`, (5) RRF Reranking, (6) Citation Validation (reject any citation whose `documentId` is not in `allowedDocumentIds`), (7) Follow-up turns.
4. When `allowedDocumentIds.isEmpty`: route cleanly to general cloud conversation with zero invented citations and clear indicator that no documents are attached.

## Phase 3: Repository & Import API Isolation
1. **Files:**
   - `mobile/lib/features/knowledge_base/presentation/document_import_actions.dart`
   - `mobile/lib/features/ai_chat/data/ai_chat_repository.dart`
   - `mobile/lib/features/knowledge_base/data/document_knowledge_repository.dart`
2. Update `DocumentImportActions.pickAndImportFile()` and `showPasteNotesDialog()` to return `Future<String?>` (the imported `documentId`) instead of `bool`.
3. Add clean methods to `AiChatRepository`:
   - `listConversationDocuments(conversationId)`
   - `attachDocument(conversationId, documentId, {linkSource})`
   - `detachDocument(conversationId, documentId)` (unlinks ONLY from that conversation)
   - `autoTitleFromFirstMessage(conversationId, userText)`
   - `regenerateLastAssistantMessage(conversationId)`
4. Update `DocumentKnowledgeRepository` deletion check: only delete physical file when `conversation_documents` count == 0 and `card_source_links` count == 0.
5. Remove global auto-linking from `AiChatTab._createChat()` (always starts with `[]`) and `AiChatConversationScreen._loadMessages()` (never auto-attaches global docs!).

## Phase 4: Shared Rich Markdown Renderer & Modern AI Chat UI
1. **New Shared Widget:** `mobile/lib/features/ai_chat/presentation/widgets/rich_markdown_message.dart` (headings, bold/italic, inline code, fenced code blocks with Copy button & forced LTR, tables with horizontal scroll, lists, Arabic RTL / English LTR).
2. **Updated Screens:**
   - `mobile/lib/features/ai_chat/presentation/ai_chat_tab.dart` (History, New Chat, Rename/Delete with confirmation, source count badge).
   - `mobile/lib/features/ai_chat/presentation/ai_chat_conversation_screen.dart` (Modern message bubbles, typing indicator, Copy/Regenerate/Stop, persistent bottom composer with attachment menu [Upload File / Paste Notes / Explicitly Share Existing Doc], conversation-specific source chips with Preview & Remove, smart auto-scroll).

## Phase 5: Integrated Study Assistant Workspace UI
1. **File:** `mobile/lib/features/study_assistant/presentation/ai_study_assistant_tab.dart`
2. Bind to isolated `session_type = 'study_assistant'` sessions via `AiChatRepository` (New Session / Switch Session).
3. Display per-session source chips (Upload / Paste / Explicitly Share / Remove), keep all 5 modes (`Explain`, `Simplify`, `Ask Material`, `Compare`, `Summarize Section`), render multi-turn conversation history with `RichMarkdownMessage`, and display interactive citations.

## Phase 6: Isolation & Regression Tests + Signed Release Verification
1. Execute full test plan (`REGRESSION_TEST_PLAN.md`: Scenarios A–H + UX/RTL/Overflow widget tests + `v6 -> v7` migration test).
2. Run `flutter analyze`, `flutter test`, Gateway `tsc` & `vitest`, and rebuild signed `app-release.apk` with existing approved keystore.
