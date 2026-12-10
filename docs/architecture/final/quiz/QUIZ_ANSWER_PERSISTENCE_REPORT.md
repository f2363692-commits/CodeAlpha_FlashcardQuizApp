# Quiz Answer Persistence & Attempt Recovery Report

**Project:** Flashcard Quiz App  
**Scope:** Phases 3 & 4 — Additive SQLite Schema Evolution (`v7 → v8`), Immediate Per-Question Persistence, Crash/Force-Stop Recovery, and Attempt Immutability.

---

## 1. Schema Evolution (`schemaVersion = 7 → 8`)

Implemented inside the single Drift SQLite database (`mobile/lib/core/database/tables.dart` and `mobile/lib/core/database/app_database.dart`):

### A. Additive Column Extensions (guarded by `PRAGMA table_info`)
- **`interactive_quizzes`**:
  - `source_ids_json` (`TEXT DEFAULT '[]'`)
  - `quiz_config_json` (`TEXT DEFAULT '{}'`)
  - `limited_source_warning` (`TEXT NULL`)
- **`quiz_questions`**:
  - `canonical_key` (`TEXT DEFAULT ''`)
  - `content_fingerprint` (`TEXT DEFAULT ''`)
  - `topic` (`TEXT DEFAULT 'General'`)
- **`quiz_attempts`**:
  - `status` (`TEXT DEFAULT 'completed'` for migrated legacy rows; `not_started`, `in_progress`, `completed`, `abandoned` for new attempts)
  - `current_question_index` (`INTEGER DEFAULT 0`)
  - `quiz_config_json` (`TEXT DEFAULT '{}'`)
  - `is_locked` (`INTEGER DEFAULT 0`, backfilled to `1` for migrated completed attempts)
  - `updated_at` (`INTEGER DEFAULT 0`)

### B. New Tables Created
1. **`quiz_attempt_answers`** (`QuizAttemptAnswers`):
   - Columns: `id`, `attempt_id` (FK -> `quiz_attempts.id` `ON DELETE CASCADE`), `question_id` (FK -> `quiz_questions.id` `ON DELETE CASCADE`), `question_type`, `user_answer_json`, `correct_answer_json`, `is_correct`, `earned_score`, `answered_at`, `time_spent_seconds`, `skipped`, `explanation`, `topic`, `source_title`, `source_locator_json`.
   - Indexed on `(attempt_id, question_id)` and `attempt_id`.
2. **`quiz_question_exposures`** (`QuizQuestionExposures`):
   - Columns: `id`, `canonical_key`, `content_fingerprint`, `question_type`, `source_id`, `topic`, `last_seen_at`, `seen_count`, `correct_count`, `wrong_count`.

### C. Legacy Data Preservation & Backfill
- `onUpgrade` (`if (from < 8)`) preserves 100% of existing `interactive_quizzes`, `quiz_questions`, `quiz_attempts`, `decks`, `flashcards`, `fsrs_states`, and `review_logs`.
- Existing `quiz_attempts` rows have their JSON `answers_json` array backfilled idempotently into `quiz_attempt_answers` (`${attemptId}_${questionId}`) and are marked `status = 'completed'`, `is_locked = 1`.
- `SyncDiagnosticsRepository.clearAllLocalData()` deletes `quizAttemptAnswers` and `quizQuestionExposures` cleanly before parent quiz tables.

---

## 2. Attempt Lifecycle & Immediate Persistence

Implemented in `InteractiveQuizRepository` (`mobile/lib/features/interactive_quiz/data/interactive_quiz_repository.dart`) and `QuizRunnerScreen` (`mobile/lib/features/interactive_quiz/presentation/quiz_runner_screen.dart`):

1. **`startAttempt(...)`**: Creates a persistent `quiz_attempts` row upfront (`not_started` or `in_progress`, `isLocked = false`) with full `quizConfigJson` snapshot.
2. **`saveQuestionAnswer(...)`**:
   - Triggered immediately whenever the user answers, edits (debounced 600ms + flushed before submit), skips, or navigates away in `QuizRunnerScreen`.
   - Checks `attRow.isLocked || status == completed`; throws `QuizAttemptLockedException` if locked.
   - Immediately grades via `QuizGrader.grade()` and upserts the row into `quiz_attempt_answers` (`${attemptId}_${questionId}`).
   - Transitions `quiz_attempts.status` to `in_progress`, updates `currentQuestionIndex` + `durationSeconds` + `updatedAt`, and records question exposure in `quiz_question_exposures`.
3. **`updateAttemptProgress(...)`**: Persists active question index and elapsed time cleanly on navigation or `PopScope` exit.
4. **Crash / Force-Stop Recovery**:
   - `getLatestResumableAttempt()` locates the latest attempt with `status IN ('in_progress', 'not_started')`.
   - `InteractiveQuizTab` surfaces a Resume banner (`متابعة الاختبار غير المكتمل` / `Resume Incomplete Quiz`), allowing one-tap continuation from `currentQuestionIndex` with all previously saved answers and elapsed timer restored from `quiz_attempt_answers`.
5. **Completion & Immutability (`completeAttempt(...)`)**:
   - Unanswered items are explicitly written as `skipped = true` in `quiz_attempt_answers`.
   - Final counts, score percentage, `completedAt`, `status = 'completed'`, and `is_locked = true` are committed atomically in a transaction.
   - Any subsequent write attempt via `saveQuestionAnswer`, `completeAttempt`, or `abandonAttempt` on that `attemptId` is rejected with `QuizAttemptLockedException`.

---

## 3. Strict Isolation from FSRS-5

- `QuizGrader`, `QuizGenerationService`, `InteractiveQuizRepository`, `QuizRunnerScreen`, and `QuizReviewScreen` have **zero write paths** to `flashcards`, `fsrs_states`, or `review_logs`.
- Both existing (`phase7_quiz_and_appshell_test.dart`) and new (`smart_quiz_variation_and_persistence_test.dart`) integration tests assert before/after counts on `fsrs_states`, `review_logs`, and `flashcards` remain unchanged.
