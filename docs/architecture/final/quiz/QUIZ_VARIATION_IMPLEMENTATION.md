# Quiz Variation, Type Control & Grounded Generation Implementation

**Project:** Flashcard Quiz App  
**Scope:** Phase 2 & Phase 2B — Non-Repetitive Quiz Generation, Difficulty Calibration, Mandatory Type Control (`single_type` / `multi_type` / `comprehensive`), and Grounded AI Support (`FREE_ONLY_MODE`).

---

## 1. Core Components Implemented

| Component | Path | Responsibility |
|---|---|---|
| **Domain Models** | `mobile/lib/features/interactive_quiz/domain/quiz_models.dart` | Defines `QuizDifficultyMode` (`easy`, `medium`, `hard`, `mixed`), `QuizTypeSelectionMode` (`singleType`, `multiType`, `comprehensive`), `QuizSourceKind` (`documents`, `flashcards`), `QuizSetupConfig`, and `QuizGenerationOutcome`. |
| **Fingerprinting Engine** | `mobile/lib/features/interactive_quiz/domain/quiz_question_fingerprint.dart` | `QuizQuestionFingerprint` generates stable `canonical_key` values and shuffle-invariant SHA-256 `content_fingerprint` hashes using `TextPreprocessor.normalizeForSearch`. |
| **Unified Generator** | `mobile/lib/features/interactive_quiz/data/quiz_generation_service.dart` | `QuizGenerationService` generates non-repeating, shuffled, difficulty-calibrated questions from documents or flashcards with zero intra-quiz duplicates and optional consent-gated AI enrichment. |
| **Repository Integration** | `mobile/lib/features/interactive_quiz/data/interactive_quiz_repository.dart` | `generateConfiguredQuiz()` and `createVariedRetakeQuiz()` persist generated quizzes, source IDs, saved configuration JSON, and limited-source notices while isolating `flashcards`, `fsrs_states`, and `review_logs`. |

---

## 2. Question Diversification & Anti-Repetition

### A. Canonical Key & Content Fingerprint
- **`QuizQuestionFingerprint.buildCanonicalKey`** builds deterministic source identifiers (`sourceKind:sourceItemId:type:vVariantIndex`) anchored to underlying document chunks/cards.
- **`QuizQuestionFingerprint.computeFingerprint`** strips surface phrasing prefixes (`"True or False:"`, `"Verify this statement:"`, `"صح أم خطأ:"`, `"تحقق من العبارة:"`, etc.), normalizes the core concept and canonicalized answer (sorting matching pairs cleanly so reordered options keep the same fingerprint), and hashes them with SHA-256.

### B. Unseen-First Prioritization & Presentation Variation
- Before assembling a quiz, `QuizGenerationService.generateBundle()` loads `quiz_question_exposures`.
- Candidate items without prior exposure (`exposureByFp[fp] == null`) are strictly prioritized over previously seen candidates.
- Within a single quiz, duplicate `canonicalKey` and duplicate `contentFingerprint` values are rejected so the same concept/question does not repeat twice in one attempt.
- **Question Order & Option Shuffling:** Final selected items are shuffled across order indices (avoiding two consecutive identical types where alternatives exist), and `mcq` choices / `matching` right-column items / `ordering` sequences are shuffled using seeded or injected `math.Random` without invalidating grading correctness.
- **Balanced Surface Phrasing:** Across retries/retakes, distinct phrasing templates (`v0`, `v1`, etc.) vary wording while keeping scientific accuracy tied directly to the extracted sentence/flashcard.

---

## 3. Difficulty Calibration (`easy`, `medium`, `hard`, `mixed`)

Each generated `QuizQuestionItem.difficulty` is driven by item structure and cognitive demand rather than label-only tagging:
- **`easy`**: Direct recognition (`true_false`, straightforward `mcq` distractors, simple recall).
- **`medium`**: Applied recall & contextual matching (`fill_blank`, standard `matching`, single-step comprehension).
- **`hard`**: Multi-step reasoning & discrimination (`ordering` sequences, structured `short_answer`, close-contrast distractors across related facts).
- **`mixed`**: Cycles across `easy`, `medium`, and `hard` cleanly across the quiz.

---

## 4. Mandatory Question Type Control

`QuizSetupConfig` enforces user intent explicitly via `QuizTypeSelectionMode`:
1. **`single_type` (`نوع واحد`):** User selects exactly 1 of the 6 question types (`mcq`, `true_false`, `fill_blank`, `matching`, `ordering`, `short_answer`). All generated questions strictly match that selected type.
2. **`multi_type` (`أنواع محددة`):** User selects `>= 2` specific question types (`QuizSetupConfig.selectedTypes`). Only those types appear, balanced via round-robin selection across selected types.
3. **`comprehensive` (`شامل لكل الأنواع`):** Selects all 6 types when source material allows, balancing coverage across all 6 types.
4. **No Silent Substitution:** If a selected type cannot be generated cleanly from limited material, `QuizGenerationService` does **not** silently inject unselected types; instead it attaches a localized `limitedMaterialNotice` / `limitedSourceWarning` explaining the exact shortage and exact reused count if reuse was permitted (`excludeRecentlyUsed`).

---

## 5. Grounded AI Quiz Generation (`FREE_ONLY_MODE`)

- When `QuizSetupConfig.useAiGeneration` is enabled on document sources and `SecureAiGatewayClient` is present, `_tryGenerateAiCandidates()` verifies privacy consent via the gateway flow (`ALLOW_PAID_MODELS` remains disabled / `FREE_ONLY_MODE` enforced).
- Generated AI candidates are restricted to `requestedTypes`, validated against source chunks (non-empty prompt, answer, explanation, valid type payload, valid `sourceDocumentId`), deduplicated via `QuizQuestionFingerprint`, and stored **only** in `interactive_quizzes` / `quiz_questions` (never written into `flashcards`).

---

## 6. Interactive UI Type Controls

`InteractiveQuizTab` (`mobile/lib/features/interactive_quiz/presentation/interactive_quiz_tab.dart`) renders:
- Three mode selector chips (`Single Type`, `Multi Type`, `Comprehensive` / Arabic equivalents).
- All 6 question types as interactive visual cards with icons, Arabic/English names, examples, and tap selection.
- Source selector (`Documents` vs `Flashcards`), document multi-select chips, difficulty chips, question count selector, AI grounded toggle, and "Exclude recently shown questions" toggle.
