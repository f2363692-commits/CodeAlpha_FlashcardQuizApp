# Academic Reasoning & Pedagogical Memory Implementation Report

**Project:** Flashcard Quiz App  
**Scope:** Phases 2, 3, 5, 6, and 8 — Professor Mode Reasoning, Teaching Levels, Explanation Styles, Document Modality Support, Adaptive Depth, and Bounded Pedagogical Memory.

---

## 1. Core Modules Implemented

| Module | File Path | Purpose |
|---|---|---|
| **Domain Models** | `mobile/lib/features/professor/domain/professor_models.dart` | Defines `ProfessorTeachingLevel`, `ProfessorExplanationStyle`, `ProfessorQuickAction`, `ProfessorSessionConfig`, `ProfessorLearningMemory`, `ProfessorDocumentProfile`, and `ProfessorSourceFormatter`. |
| **Unified Reasoning Service** | `mobile/lib/features/professor/data/professor_mode_service.dart` | Orchestrates scoped domain profiling (`buildScopedProfile`), rubric assembly (`buildSystemInstruction`), bounded history trimming (`buildBoundedHistory`), online `HybridRagEngine` execution, offline Classical NLP synthesis, and per-session learning memory updates. |
| **Database Schema `v8 → v9`** | `mobile/lib/core/database/tables.dart`, `mobile/lib/core/database/app_database.dart` | Adds `professor_config_json` and `learning_memory_json` to `chat_conversations` via idempotent `PRAGMA table_info` migration (`schemaVersion => 9`). |
| **Integrated Services** | `mobile/lib/features/ai_chat/data/ai_chat_repository.dart`, `mobile/lib/features/study_assistant/data/ai_study_assistant_service.dart` | Routes active Professor Mode sessions through `ProfessorModeService` while leaving disabled/default sessions untouched. |

---

## 2. Pedagogical Methodology & Adaptive Depth

1. **Four Live-Switchable Teaching Levels (`ProfessorTeachingLevel`):**
   - `beginner` (`مبتدئ (تأسيسي)`): intuition from first principles, plain analogies, explicit basic definitions.
   - `intermediate` (`متوسط (تفصيلي)`): technical clarity, mechanisms, practical workflow, topic links.
   - `advanced` (`متقدم (تقني عميق)`): deep scientific rigor, edge cases, complexity/trade-offs, formal mechanisms.
   - `academic` (`أكاديمي (تحليل ونقد)`): university-level scholarly structure, critical evaluation, theoretical comparison, and justified evidence synthesis.

2. **Nine Explanation Styles (`ProfessorExplanationStyle`):**
   - `simplified` (`شرح مبسط`)
   - `detailed` (`شرح تفصيلي`)
   - `academic` (`شرح أكاديمي`)
   - `stepByStep` (`خطوة بخطوة`)
   - `practicalExamples` (`أمثلة تطبيقية`)
   - `compareConcepts` (`مقارنة مفاهيم`)
   - `formulaAlgorithmAnalysis` (`تحليل معادلة/خوارزمية`)
   - `chapterReview` (`مراجعة فصل كامل`)
   - `scientificTerms` (`شرح المصطلحات العلمية`)

3. **Adaptive Response Length & 8-Step Structure:**
   - Narrow factual queries (`<= 7` words outside detailed/academic/step-by-step/chapter-review styles) receive concise `2–5` sentence grounded answers with direct citations instead of forced long lectures.
   - Conceptual and teaching requests follow the 8-part pedagogical rubric proportionally: scientific definition -> core intuition -> mechanism -> importance -> applied example -> connections across concepts -> common misconceptions -> concise takeaway.

---

## 3. Document Comprehension Across Extracted Modalities

`ProfessorModeService.buildScopedProfile(Set<String> documentIds)` builds a bounded domain snapshot strictly from extracted records inside `documents`, `document_sections`, `document_chunks`, and `document_unit_reports`:
- Supports PDF, DOCX, PPTX (+ speaker notes), XLSX, TXT, Markdown, CSV, OCR image pages, and STT audio transcripts seamlessly via existing extraction tables.
- Identifies chapter/section outlines (`document_sections.heading`, `startUnit..endUnit`), key terms (`ClassicalNlpProcessor.rake`), and technical equation/definition/table lines (`=`, `∑`, `∫`, `O(...)`, `contentType == 'table'`).
- Inspects `document_unit_reports` for `needs_ocr`, `needs_stt`, `failed`, or `skipped` units so the assistant never pretends to read or interpret an un-extracted diagram, chart, or audio segment.

---

## 4. Bounded Per-Conversation Learning Memory

`ProfessorLearningMemory` persists inside `chat_conversations.learning_memory_json` (strictly isolated per conversation/session) with hard capacity limits:
- `currentTopic` (max 120 chars)
- `explainedConcepts` (max 12 items FIFO)
- `clarificationPoints` (max 8 items FIFO)
- `recentQuestions` (max 6 items FIFO)
- `suspectedKnowledgeGaps` (max 5 exploratory observations, framed carefully without asserting unverified mastery claims)
- `rollingSummary` (max 600 chars updated deterministically when conversation history grows beyond 8 turns)
