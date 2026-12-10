# Professor Mode Architecture & Audit Report — Flashcard Quiz App

**Date:** 2026-12-08 (`AST`)  
**Scope:** Phase 1 Architecture Audit & Integration Blueprint for **Professor Mode — Academic Expert Teaching System** across `AI Study Assistant` and `AI Chat`.

---

## 1. Phase 1 Architecture Audit Findings

| Audited Component | File | Current Role & Reuse Assessment |
|---|---|---|
| **AI Study Assistant** | `mobile/lib/features/study_assistant/data/ai_study_assistant_service.dart` | Exposes 5 study modes (`explainTopic`, `simplifyConcept`, `answerFromMaterial`, `compareConcepts`, `summarizeSection`) + read-only FSRS insight. Routes through `HybridRagEngine`. Can adopt `ProfessorModeService` directly when Professor Mode is enabled without breaking existing mode behavior. |
| **AI Chat Repository** | `mobile/lib/features/ai_chat/data/ai_chat_repository.dart` | Manages both `chat` and `study_assistant` conversations in `chat_conversations`, relational source scoping via `conversation_documents`, and turn persistence in `chat_messages`. Ideal single host for Professor Mode per-session settings and learning memory. |
| **Hybrid RAG Engine** | `mobile/lib/features/rag/data/hybrid_rag_engine.dart` | Combines FTS5/BM25 lexical search, offline `LocalVectorStoreService` Float32 semantic search, RRF + term-overlap reranking, strict `documentIds` filtering, Arabic/English overview fallback, readability scoring, and strict fabricated-citation rejection. Handles `answerGrounded` & `answerConversational`. |
| **Vector Store** | `mobile/lib/features/rag/data/local_vector_store_service.dart` | Local Float32 vector retrieval strictly scoped by `documentIds` — reused directly with zero duplication. |
| **Extraction & Ingestion** | `mobile/lib/features/extraction/data/unified_extraction_pipeline.dart`, `document_knowledge_repository.dart`, `document_storage_service.dart`, `ocr_stt_ingestion_service.dart` | Already extracts PDF (`page`), DOCX, PPTX (`slide` + notes), XLSX (`sheet`), TXT/MD (`heading`/`section`), CSV (`row`), OCR images (`ocr_page`, `image_index`), and STT audio (`startMs`/`endMs`), storing `document_sections`, `document_chunks.source_locator_json`, and `document_unit_reports` (`needs_ocr`/`needs_stt`). |
| **Gateway (`FREE_ONLY_MODE`)** | `mobile/lib/features/ai_gateway/data/secure_ai_gateway_client.dart`, `gateway/src/index.ts` | `/v1/ai/complete` accepts structured `messages`, `temperature`, and `max_tokens` natively while enforcing `FREE_ONLY_MODE`, JWT, and ECDSA PoP. **Audit proves zero changes to Cloudflare Gateway are required.** |
| **Offline Responder** | `mobile/lib/features/rag/data/offline_study_responder.dart` | Builds Classical NLP (`RAKE`) study answers when offline; will be complemented cleanly by Professor Mode offline synthesis using active level, style, and verified locators. |

---

## 2. Database Need Assessment (`schemaVersion = 8 → 9`)

- **Decision:** Keep the existing single Drift SQLite database (`app_database.dart`) and extend `chat_conversations` cleanly rather than creating a new database or duplicating knowledge tables.
- **Actual Schema Need:** Persist Professor Mode configuration (`enabled`, `teaching_level`, `explanation_style`, `allow_general_explanatory_notes`) and bounded pedagogical learning memory (`current_topic`, `explained_concepts`, `clarification_points`, `recent_questions`, `rolling_summary`, `suspected_knowledge_gaps`) per isolated conversation/session across app restarts.
- **Additive Columns on `chat_conversations` (guarded by `PRAGMA table_info`):**
  1. `professor_config_json` (`TEXT NOT NULL DEFAULT '{}'`)
  2. `learning_memory_json` (`TEXT NOT NULL DEFAULT '{}'`)
- **Isolation Guarantee:** Stored on each `chat_conversations` row, automatically scoped per conversation/session and automatically removed via `ON DELETE CASCADE` on conversation deletion and inside `SyncDiagnosticsRepository.clearAllLocalData()`.

---

## 3. Target Integration Design (Zero Service Duplication)

1. **`ProfessorModeService` (`mobile/lib/features/professor/data/professor_mode_service.dart`):**
   - Orchestrates scoped Domain Profile construction (`documents`, `document_sections`, `document_chunks`, `document_unit_reports` filtered strictly by `allowedDocIds`), context-budgeted prompt construction (capped chunks + bounded history + rolling summary), level/style rubrics, adaptive response depth, and offline Professor synthesis.
   - Delegates all LLM completions to the existing `HybridRagEngine` (`FREE_ONLY_MODE` + citation verification + abstention/disclosure).
2. **`AiChatRepository` & `AiStudyAssistantService`:**
   - Default to existing behavior when Professor Mode is OFF (`enabled == false`).
   - Route cleanly through `ProfessorModeService` when enabled, preserving per-conversation `conversation_documents` scoping and updating per-session `learning_memory_json`.
3. **UI Integration (`professor_mode_controls.dart`):**
   - Shared UI controls embedded cleanly in both `AiStudyAssistantTab` and `AiChatConversationScreen`: Professor Mode switch, 4 Teaching Levels, 9 Explanation Styles, Scoped Subject Profile/Memory inspector, formatted locator citations, and 5 quick follow-up action buttons (`Explain More`, `Simplify`, `More Examples`, `Compare`, `Step-by-Step`).
