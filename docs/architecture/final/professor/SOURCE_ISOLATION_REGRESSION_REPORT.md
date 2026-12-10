# Source Isolation & Regression Report (Professor Mode Upgrade)

**Project:** Flashcard Quiz App  
**Verification Date:** 2026-12-08

---

## 1. Strict Per-Conversation / Per-Session Isolation Enforcement

1. **Database & Repository Layer (`AiChatRepository`):**
   - Both Professor Mode ON and Professor Mode OFF read `allowedDocIds` strictly from `conversation_documents` for the active `conversationId` (`EMPTY SET = ZERO DOCUMENTS`).
   - Added `professor_config_json` and `learning_memory_json` columns directly on `chat_conversations` so each session's teaching configuration and learning memory are strictly scoped per conversation and deleted automatically on `deleteConversation()` (`ON DELETE CASCADE`).
   - Returned citations pass a post-filter (`where((c) => allowedDocIds.contains(c.documentId))`) before saving to `chat_messages`.
2. **Professor Service Layer (`ProfessorModeService`):**
   - `buildScopedProfile(Set<String> documentIds)` immediately returns `ProfessorDocumentProfile.empty()` if `documentIds.isEmpty` and queries `documents`, `document_sections`, `document_chunks`, and `document_unit_reports` with `isIn(ids)` filters only.
   - Cross-conversation tests prove Document B (`quantum_crypto.md`) never enters Conversation A prompts or citations, and Conversation B's `learningMemory` remains clean (`isEmpty == true`) after Conversation A turns.

---

## 2. Full App Regression Safety (`113 / 113` Passed)

All pre-existing regression suites passed cleanly after all Professor Mode edits:
- `source_isolation_and_migration_v7_test.dart` (`2 / 2`) — Scenarios A–H strict isolation & migration `v6 → v7`.
- `final_open_ended_arabic_ai_routing_test.dart` (`1 / 1`) — Arabic/English open-ended routing & general fallback.
- `phase6_embeddings_rag_chat_assistant_test.dart` (`2 / 2`) — Hybrid RAG, Vector store, AI Chat persistence & 5 existing Assistant modes.
- `study_assistant_summarize_test.dart` (`2 / 2`) & `modern_chat_and_markdown_test.dart` (`2 / 2`) — Existing Study Assistant & AI Chat UI contracts.
- `smart_quiz_variation_and_persistence_test.dart` (`4 / 4`), `phase7_quiz_and_appshell_test.dart` (`3 / 3`), & `smart_quiz_ui_test.dart` (`1 / 1`) — Interactive Quiz + FSRS-5 isolation.
- `fsrs5_engine_test.dart`, `phase4_ai_generator_e2e_test.dart`, `phase5_ocr_stt_and_benchmark_test.dart`, `multimodal_import_ocr_stt_test.dart`, `services_e2e_audit_test.dart`, and all remaining unit/widget tests (`0` failures across all `113` tests).
