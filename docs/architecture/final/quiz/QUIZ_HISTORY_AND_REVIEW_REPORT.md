# Quiz History & Attempt Review Report

**Project:** Flashcard Quiz App  
**Scope:** Phase 5 — Permanent Quiz History Timeline, Saved Configurations, and Immutable Per-Question Attempt Review Screen.

---

## 1. Quiz History Data & Filtering

Implemented in `InteractiveQuizRepository.listAttemptHistory()` and the **History** tab (`السجل والمراجعة` / `History`) of `InteractiveQuizTab`:

- **Chronological Listing:** Orders all `quiz_attempts` by `startedAt DESC` joined with parent `interactive_quizzes` metadata (`title`, `sourceIds`, `quizConfigJson`, `limitedSourceWarning`).
- **Status Filtering:** Supports filtering across `All`, `Completed`, `In Progress`, and `Abandoned` (`QuizAttemptStatus`).
- **Per-Attempt Summary Metrics Displayed:**
  - Attempt timestamp (`DateTime.fromMillisecondsSinceEpoch(...).toLocal()`)
  - Attempt duration (`durationSeconds`)
  - Saved configuration summary (Type selection mode: `Single Type` / `Multi Type` / `Comprehensive`, Difficulty mode)
  - Score percentage & correct ratio (`correctCount / totalQuestions`)
  - Clear status badge (`Completed` / `In Progress` / `Abandoned`)
- **Direct Actions from History Cards:**
  - **In-Progress Attempts:** One-tap `Resume` (`استكمال المحاولة`) opening `QuizRunnerScreen(resumeAttemptId: attempt.id)`.
  - **Completed Attempts:** One-tap `Review Answers` (`مراجعة الإجابات`) opening `QuizReviewScreen(attemptId: attempt.id)` AND one-tap `Retake Varied` (`إعادة بمجموعة مختلفة`) calling `createVariedRetakeQuiz()`.

---

## 2. Dedicated Quiz Review Screen (`QuizReviewScreen`)

Implemented in `mobile/lib/features/interactive_quiz/presentation/quiz_review_screen.dart` backed by `InteractiveQuizRepository.getAttemptReview(attemptId)`:

### A. Filter & Action Header
- Summary Card showing quiz title, score percentage, `correctCount / totalQuestions`, duration, and completion timestamp.
- One-tap actions:
  - **Retake with Varied Questions** (`إعادة بمجموعة أسئلة مختلفة`) -> launches a non-repeating varied quiz using the saved `QuizSetupConfig`.
  - **Remediation Quiz** (`اختبار علاجي`) -> when missed items exist, creates a targeted quiz on wrong/skipped items.
- Inline filter chips: **All**, **Incorrect** (wrong + skipped), **Correct**.

### B. Exact Per-Question Review Fields Rendered
Every question card displays cleanly in both Arabic RTL and English LTR:
- Type badge + Difficulty badge
- **Question / السؤال** (`question.prompt`)
- **User Answer / إجابة المستخدم** (or `Skipped` / `تم التخطي` when skipped)
- **Correct Answer / الإجابة الصحيحة** (formatted cleanly for MCQ, True/False, Fill-Blank, Matching map, Ordering sequence, and Short Answer)
- **Status / الحالة** (`Correct` / `Incorrect` / `Incorrect (Skipped)`)
- **Explanation / التفسير** (`answer.explanation` with fallback to `question.explanation`)
- **Source / المصدر** (`sourceTitle` + parsed locator metadata from `sourceLocatorJson` such as page/section/timestamp when available)

---

## 3. Immutability Guarantee During Review

- `QuizReviewScreen` is strictly read-only on the reviewed attempt's persisted answers (`quiz_attempt_answers`) and status (`isLocked = true`).
- Re-taking from `QuizReviewScreen` creates a new `interactive_quizzes` + `quiz_attempts` row (`createVariedRetakeQuiz` / `createRemediationQuizFromAttempt`) and **never overwrites** prior attempt records.
