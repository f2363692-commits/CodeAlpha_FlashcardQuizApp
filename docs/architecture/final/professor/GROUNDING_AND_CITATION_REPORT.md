# Grounding, Citation & Anti-Hallucination Report

**Project:** Flashcard Quiz App  
**Scope:** Phase 4 — Grounded Academic Reasoning over Hybrid RAG (`FTS5/BM25` + `LocalVectorStoreService` + `RRF` + Verification Gate).

---

## 1. Grounded Retrieval & Context Budget Enforcement

- All retrieval executes through the existing `HybridRagEngine.retrieve()` pipeline combining:
  - SQLite `FTS5` / portable `BM25` lexical search (`AdaptiveLexicalSearchEngine`)
  - Local offline Float32 cosine vector search (`LocalVectorStoreService`)
  - Reciprocal Rank Fusion (`rrfK = 60`) + bilingual term-overlap reranking + readability scoring + Arabic stem/overview fallback
- **Context Window Protection (`HybridRagEngine._appendBoundedChunks` & `ProfessorModeService.buildBoundedHistory`):**
  - Whole files are never pasted into prompts.
  - Retrieved `SOURCE_CHUNKS` are capped (`topK = 6` normally, `8` for `chapterReview`/`compareConcepts`) and character-bounded (`maxTotalChars = 7200`, `maxChunkChars = 1400`).
  - Prior conversation history is capped at `<= 8` turns (`<= 340` chars per turn) plus compact `SESSION_LEARNING_SUMMARY` (`<= 600` chars).

---

## 2. Two-Tier Evidence Separation & Honest Abstention

1. **Strict Evidence Prioritization & Tagging:**
   - System instructions explicitly enforce separating **`[من الملف / From Your Sources]`** from **`[إضافة تفسيرية من المعرفة العامة (غير واردة في الملف) / General Explanatory Note (Not in File)]`**.
   - Model inferences or outside explanations are forbidden from being presented as verbatim source statements.
2. **Strict Grounded Mode vs Explanatory Mode:**
   - When `ProfessorSessionConfig.allowGeneralExplanatoryNotes == false`, `ProfessorModeService` routes through `HybridRagEngine.answerGrounded()` which sets `abstained = true` cleanly whenever evidence is absent or weak.
   - Even offline (`_buildOfflineProfessorResponse`), responses return explicit insufficient-evidence notices and invite the user to attach an appropriate source rather than guessing.
3. **Fabricated Source & Unextracted Figure Protection:**
   - `HybridRagEngine._verifyAndBuildResponse()` rejects any citation whose `chunk_id` does not belong to the retrieved scoped chunks (`sawFabricatedChunkId` guard), verified in tests (`fabricated-nonexistent-chunk-999` stripped cleanly).
   - `ProfessorDocumentProfile.unextractedWarnings` injects explicit `UNEXTRACTED_UNITS (DO NOT CLAIM CONTENT)` instructions when `document_unit_reports` contain pending OCR/STT/failed units (`WARN_IMAGE_PENDING_OCR`, etc.).

---

## 3. Verbatim Locator Formatting (`ProfessorSourceFormatter`)

- Formats real metadata from `source_locator_json` cleanly in Arabic & English (`ص X`, `شريحة X`, `ورقة X`, `صف X`, `القسم`, `صورة #X`, `[MM:SS–MM:SS]`).
- Never invents missing page numbers or chapter names when absent from the extracted metadata.
