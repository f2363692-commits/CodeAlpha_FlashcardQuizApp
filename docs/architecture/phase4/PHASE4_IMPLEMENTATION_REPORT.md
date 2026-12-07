# Phase 4 Implementation Report — AI Flashcard Generator & AI QA Pipeline

- **Date:** `2026-12-06`
- **Status:** **COMPLETE & VERIFIED** (`flutter analyze --no-pub`: `0` issues; `flutter test --no-pub`: `88 / 88` passed; `gateway` `workerd` tests: `12 / 12` passed).
- **Operational Track Note:** Remote Cloudflare staging deployment (`wrangler deploy` with rotated secrets) and Google Play Console Internal Testing Play Integrity verification remain tracked as an independent operational track and are **not** marked complete until real staging & Internal Testing evidence is collected.

---

## 1. Components Implemented

1. **9-Type AI Flashcard Models & Approved 7-Model Allowlist (`mobile/lib/features/ai_generator/domain/ai_flashcard_models.dart`):**
   - `ApprovedFreeModelCatalog`: restricts selection strictly to the **7 live-verified `$0` models** approved in Phase 3 (`2` Google AI Studio, `1` OpenRouter, `4` UnoRouter; **`0` Groq**, **`0` paid**).
   - `AiCardType`: implements all **9** required card types (`qa`, `mcq`, `true_false`, `fill_blank`, `definition`, `comparison`, `cause_effect`, `application`, `formula_step`).
   - `AiFlashcardDraft`, `SourceChunkContext`, `AiQaRejection`, `AiGenerationBatchResult`.
2. **4-Gate AI QA Pipeline (`mobile/lib/features/ai_generator/domain/ai_flashcard_qa_pipeline.dart`):**
   - **Gate 1 — Schema Validation:** strict JSON parsing, 9-type enum check, required fields, MCQ `>= 2` options with answer match, True/False AR+EN polarity check, Fill-in-the-Blank marker check.
   - **Gate 2 — Grounding Verification:** verifies `source_chunk_id` exists in the document and verifies `source_quote` and answer concepts against `chunk.rawText` using Phase 2 `TextPreprocessor` and `BilingualTokenizer`.
   - **Gate 3 — Deduplication:** uses Phase 2 `CosineSimilarityAnalyzer` and `JaccardSimilarityAnalyzer` against both existing target-deck cards and earlier drafts in the same batch.
   - **Gate 4 — Contradiction Detection:** detects source-vs-answer polarity inversions and cross-card opposing answers for the same question.
3. **AI Flashcard Generator Service (`mobile/lib/features/ai_generator/data/ai_flashcard_generator_service.dart`):**
   - Enforces `ApprovedFreeModelCatalog` and `PrivacyConsentService` fail-fast BEFORE creating any `AiJob` or touching the network (`0` HTTP calls on unapproved model or missing consent).
   - Routes 100% of inference requests through `SecureAiGatewayClient` with explicit `'mode': 'FREE_ONLY_MODE'`.
   - Tracks chunk-level execution through `AiJobManager`.
   - Supports single-draft regeneration (`regenerateDraft`) through the same 4-gate QA pipeline.
   - Saves approved drafts strictly through the existing **`FlashcardRepository.createFlashcard(...)`** (leaving `FSRS-5` and `SyncOutbox` 100% untouched), plus `flashcard_metadata` and immutable `card_source_links` snapshots (`ON DELETE SET NULL` so approved cards and citations survive source document deletion).
4. **Review, Edit Explanation, Regenerate & Save UI (`mobile/lib/features/ai_generator/presentation/ai_draft_review_screen.dart`) + Riverpod Wiring (`mobile/lib/app/providers.dart`):**
   - `AiDraftReviewScreen` with `_EditDraftDialog` (inline editing of question, answer, and explanation), single-draft regeneration hook, reject/restore toggle, QA rejection summary banner, and batch Approve & Save.
   - Wired `secureAiGatewayClientProvider`, `aiFlashcardQaPipelineProvider`, and `aiFlashcardGeneratorServiceProvider` in `providers.dart`.
