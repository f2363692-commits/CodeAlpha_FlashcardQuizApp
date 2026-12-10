# Quiz Performance Analytics Report

**Project:** Flashcard Quiz App  
**Scope:** Phase 6 — Cross-Attempt Performance Aggregation Derived Strictly from Quiz History (`quiz_attempts` & `quiz_attempt_answers`), Isolated from `FSRS-5`.

---

## 1. Analytics Aggregation Pipeline

Implemented in `InteractiveQuizRepository.getAnalyticsSummary()` (`mobile/lib/features/interactive_quiz/data/interactive_quiz_repository.dart`) and typed models in `quiz_models.dart`:

- **Models:**
  - `QuizPerformanceBucket`: `correctCount`, `incorrectCount`, `skippedCount`, `totalAnswered`, computed `accuracyPercent`.
  - `QuizTrendPoint`: `attemptId`, `quizTitle`, `completedAt`, `scorePercent`.
  - `QuizAnalyticsSummary`: `completedCount`, `inProgressCount`, `averageScorePercent`, `bestScorePercent`, `totalCorrect`, `totalIncorrect`, `totalSkipped`, `performanceByType`, `performanceByTopic`, `timelineTrend`, plus `weakestTypes` and `weakestTopics` helpers.
- **Data Sources:** Reads exclusively from `quiz_attempts` (filtered to `status == 'completed'`) and `quiz_attempt_answers`.
- **FSRS-5 Separation:** Performs zero reads or writes on `fsrs_states`, `review_logs`, or card ease/stability metrics.

---

## 2. Computed Metrics & Analytics Tab UI

Presented inside the **Analytics** tab (`الأداء` / `Analytics`) of `InteractiveQuizTab`:

1. **Top KPI Cards:**
   - **Completed Quizzes** (`الاختبارات المكتملة` / `completedCount`, plus active `inProgressCount` context)
   - **Average Score** (`متوسط الدرجات` / `averageScorePercent`)
   - **Best Score** (`أفضل درجة` / `bestScorePercent`)
   - **Totals Breakdown** (`totalCorrect`, `totalIncorrect`, `totalSkipped`)
2. **Performance by Question Type (`performanceByType`):**
   - Visual accuracy progress bars + exact `percent (correct/total)` across all practiced question types (`mcq`, `true_false`, `fill_blank`, `matching`, `ordering`, `short_answer`).
3. **Performance by Topic (`performanceByTopic`):**
   - Sorted weakest-first accuracy bars highlighting specific study topics (`topic` column persisted per question/answer) where accuracy lags.
4. **Score Trend Over Time (`timelineTrend`):**
   - Chronological list/timeline of completed attempt scores (`quizTitle`, timestamp, `scorePercent`) tracking improvement across sessions.

---

## 3. Verification Coverage

- Tested across multi-attempt histories in `mobile/test/integration/smart_quiz_variation_and_persistence_test.dart`:
  - Verifies exact `completedCount`, `averageScorePercent`, `bestScorePercent`, `totalCorrect`, `totalIncorrect`, `totalSkipped`, per-type accuracy buckets, and timeline points.
  - Tested in live Flutter UI in `mobile/test/widget/smart_quiz_ui_test.dart` confirming `متوسط الدرجات` and `الأداء حسب نوع السؤال` render cleanly in RTL without layout overflow.
