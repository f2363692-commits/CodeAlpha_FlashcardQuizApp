# Source Isolation Implementation Report

**Date:** 2026-12-07  
**Status:** Implemented & verified across SQLite, FTS5, BM25, Local Vector Store, Hybrid RAG, AI Chat, Study Assistant, and UI (`flutter analyze` = 0 issues, `105/105` Flutter tests passed).

---

## 1. Root Causes Fixed
1. **Relational Join Table (`conversation_documents`):** Replaced reliance on legacy unvalidated JSON arrays and global `listActiveDocuments()` calls with composite PK `(conversation_id, document_id)` in `conversation_documents` (`ON DELETE CASCADE` on both FKs) + `session_type` (`'chat'` | `'study_assistant'`) on `chat_conversations`.
2. **Zero Global Auto-Linking:**
   - `AiChatRepository.createConversation()` defaults `selectedDocumentIds = const []` (0 sources).
   - `AiChatTab._createChat()` always starts with `[]`.
   - Removed the auto-link-on-empty bug from `AiChatConversationScreen._loadState()` (previously `_loadMessages()`).
   - `DocumentImportActions.pickAndImportFile()` / `showPasteNotesDialog()` return `documentId` so only the newly uploaded file is linked via `attachDocument(conversationId, docId)`.
   - Existing library documents can ONLY be added to another conversation or study session via explicit user selection (`_showExplicitSharePicker` / `_shareExistingDoc` with `linkSource = 'explicit_share'`).
3. **Zero Empty-Set Global Search Fallback:**
   - Fixed `SqliteFts5LexicalEngine.search()`, `DartBm25TableLexicalEngine.search()`, `LocalVectorStoreService.semanticSearch()`, and `HybridRagEngine.retrieve()` / `_arabicAndOverviewFallback()` so `documentIds != null && documentIds.isEmpty` **immediately returns `[]`**.
   - Added runtime citation isolation guard in `AiChatRepository.sendMessage()` rejecting any citation outside `allowedDocIds`.
4. **Study Assistant Session Isolation:**
   - Wired `AiStudyAssistantTab` to `session_type = 'study_assistant'` sessions backed by `conversation_documents`, with `New Study Session`, `Switch Session`, and per-session source add/share/remove chips.
5. **Reference-Safe Deletion:**
   - Detaching a source removes only `(conversation_id, document_id)`; deleting a conversation cascades only its own messages/links; `DocumentKnowledgeRepository.deleteDocumentIfUnreferenced()` preserves shared files whenever any `conversation_documents` or `card_source_links` reference remains.

## 2. Verification Audit of `listActiveDocuments()`
Grepped all of `mobile/lib/`:
- `ai_chat_tab.dart`: **0 calls**
- `ai_chat_conversation_screen.dart:332`: **ONLY** inside explicit user library share dialog (`_showExplicitSharePicker`)
- `ai_study_assistant_tab.dart:148`: **ONLY** inside explicit user library share dialog (`_shareExistingDoc`)
- `ai_generator_tab.dart:275` & `interactive_quiz_tab.dart:193`: user document pickers for Generator / Quiz tabs.
- Zero calls determine automatic conversation or session retrieval scope.

## 3. Files Modified / Added
- `mobile/lib/core/database/tables.dart` & `app_database.dart` (& `app_database.g.dart`)
- `mobile/lib/features/search/data/sqlite_fts5_lexical_engine.dart`
- `mobile/lib/features/search/data/dart_bm25_table_lexical_engine.dart`
- `mobile/lib/features/rag/data/local_vector_store_service.dart`
- `mobile/lib/features/rag/data/hybrid_rag_engine.dart`
- `mobile/lib/features/knowledge_base/data/document_knowledge_repository.dart`
- `mobile/lib/features/knowledge_base/presentation/document_import_actions.dart`
- `mobile/lib/features/ai_chat/data/ai_chat_repository.dart`
- `mobile/lib/features/ai_chat/presentation/ai_chat_tab.dart`
- `mobile/lib/features/ai_chat/presentation/ai_chat_conversation_screen.dart`
- `mobile/lib/features/ai_chat/presentation/widgets/rich_markdown_message.dart`
- `mobile/lib/features/study_assistant/presentation/ai_study_assistant_tab.dart`
- `mobile/test/integration/source_isolation_and_migration_v7_test.dart`
- `mobile/test/widget/modern_chat_and_markdown_test.dart`
