# Phase 7 — Interactive Quiz & FSRS-5 Isolation Report

**Date:** 2026-12-06  
**Scope:** Verification of all 6 interactive question types, offline deterministic grading, remediation quiz generation, Knowledge Base document quiz generation, attempt persistence, and strict `FSRS-5` isolation.

---

## 1. Six Supported Question Types

Defined in [quiz_models.dart](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/interactive_quiz/domain/quiz_models.dart) (`QuizQuestionType`) and graded 100% offline in [quiz_grader.dart](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/interactive_quiz/domain/quiz_grader.dart):

| # | Question Type | Enum Key | Input Format | Offline Grading Rule |
|---|---|---|---|---|
| 1 | Multiple Choice | `mcq` | Selected option index / text | Exact normalized match against canonical answer |
| 2 | True / False | `true_false` | Boolean (`true`/`false`, `صح`/`خطأ`) | Bilingual AR+EN boolean normalization & exact match |
| 3 | Fill in the Blank | `fill_blank` | Free-text string | Arabic diacritic/Alef/Ta-Marbuta + English case/punctuation normalization against accepted answer variants |
| 4 | Matching | `matching` | `Map<String, String>` pairs | Exact key→value pair verification across all expected pairs |
| 5 | Ordering | `ordering` | Ordered `List<String>` sequence | Strict positional sequence equality |
| 6 | Short Answer | `short_answer` | Bilingual paragraph / phrase | Normalized token-overlap & required-keyword threshold check (AR+EN) |

---

## 2. Core Quiz Features Verified

Implemented in [interactive_quiz_repository.dart](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/interactive_quiz/data/interactive_quiz_repository.dart) and surfaced in [interactive_quiz_tab.dart](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/interactive_quiz/presentation/interactive_quiz_tab.dart):

1. **Difficulty Levels**: `easy`, `medium`, `hard` (`QuizDifficulty`).
2. **Optional Countdown Timer**: Configurable `timerSeconds` (nullable for untimed practice); UI supports live countdown with automatic submit or pause-free completion.
3. **Post-Answer Explanations**: Every `QuizQuestionResult` returns the canonical explanation and correctness feedback after submission.
4. **Local Persistence & Offline Operation**: All quizzes, questions, and attempts persist in SQLite (`interactive_quizzes`, `quiz_questions`, `quiz_attempts`). Taking, grading, reviewing, and generating remediation quizzes require **zero network access**.
5. **Remediation Quizzes on Missed Items**: `createRemediationQuizFromAttempt(attemptId)` filters strictly to missed questions from the source attempt, marks `isRemediation = true`, links `parentAttemptId`, and saves a focused retry quiz locally.
6. **Knowledge Base Document Quiz Generation**: `generateOfflineQuizFromDocument(documentId)` reads persisted chunks from `document_chunks` and builds a grounded multi-type quiz offline with `sourceChunkId` traceability.
7. **Read-Only Weakness Analytics**: `getWeaknessSummary()` aggregates missed topics/question types from `quiz_attempts` so `AiStudyAssistantService` can read weakness signals without touching `FSRS-5`.

---

## 3. Strict FSRS-5 Protection Proof

Verified directly in [phase7_quiz_and_appshell_test.dart](file:///E:/Flashcard%20Quiz%20App/mobile/test/integration/phase7_quiz_and_appshell_test.dart):

- Before running a full 6-question quiz attempt + remediation quiz generation, a flashcard's `fsrs_states` row (`stability`, `difficulty`, `dueAt`, `reps`, `lapses`) and the global `review_logs` row count are snapshotted.
- After submitting graded attempts (including intentional wrong answers across multiple types) and generating a remediation quiz:
  - `review_logs` count is **unchanged (`0` new rows)**.
  - `fsrs_states` values (`stability`, `difficulty`, `reps`, `lapses`, `dueAt`) are **bit-for-bit identical**.
  - `quiz_attempts` is stored exclusively in its dedicated table, completely decoupled from `review_logs`.

---

## 4. Test Execution Evidence

- Test file: [phase7_quiz_and_appshell_test.dart](file:///E:/Flashcard%20Quiz%20App/mobile/test/integration/phase7_quiz_and_appshell_test.dart)
- Result: **`2 / 2` PASSED** in `2s` (and part of **`95 / 95` PASSED** full suite).
