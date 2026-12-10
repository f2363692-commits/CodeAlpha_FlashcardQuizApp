# Quiz System Audit & Implementation Plan — Flashcard Quiz App

**Date:** 2026-12-07 (`AST`)  
**Scope:** Full read-only audit of the existing Phase 7 Interactive Quiz architecture, database schema (`v7`), quiz generation, grading, persistence, UI flows, and tests prior to implementation.

---

## 1. Audited Files & Architecture Inventory

| Layer | File | Current Responsibility |
|---|---|---|
| **Database Tables** | `mobile/lib/core/database/tables.dart` | Defines `InteractiveQuizzes`, `QuizQuestions`, `QuizAttempts` (strictly isolated from `FsrsStates` and `ReviewLogs`). |
| **Database Migration** | `mobile/lib/core/database/app_database.dart` | Current `schemaVersion => 7`; quiz tables added in `from < 6`. |
| **Domain Models** | `mobile/lib/features/interactive_quiz/domain/quiz_models.dart` | `QuizQuestionType` (6 types: `mcq`, `true_false`, `fill_blank`, `matching`, `ordering`, `short_answer`), `QuizQuestionItem`, `InteractiveQuizItem`, `GradedQuestionResult`, `QuizAttemptRecord`. |
| **Grader** | `mobile/lib/features/interactive_quiz/domain/quiz_grader.dart` | Deterministic 100% offline bilingual AR/EN grader for all 6 types using `TextPreprocessor` and `BilingualTokenizer`. |
| **Repository** | `mobile/lib/features/interactive_quiz/data/interactive_quiz_repository.dart` | `createQuiz`, `generateOfflineQuizFromDocument`, `submitAttempt`, `createRemediationQuizFromAttempt`, `listQuizzes`, `getQuestions`, `getAttemptsForQuiz`, `getWeaknessSummary`. |
| **Setup & List UI** | `mobile/lib/features/interactive_quiz/presentation/interactive_quiz_tab.dart` | Basic difficulty selector (`easy`/`medium`/`hard`), 5m timer toggle, button to generate from flashcards or per-document, and flat list of saved quizzes. |
| **Runner UI** | `mobile/lib/features/interactive_quiz/presentation/quiz_runner_screen.dart` | Renders all 6 question types at once, countdown timer, in-memory `_answers` map, single final `Submit` action, inline results screen, and remediation trigger. |
| **Clear All Hook** | `mobile/lib/features/sync/data/sync_diagnostics_repository.dart` | Clears `quizAttempts`, `quizQuestions`, `interactiveQuizzes` during `clearAllLocalData()`. |
| **Integration Tests** | `mobile/test/integration/phase7_quiz_and_appshell_test.dart` | Tests 6-type grading, remediation, offline document quiz, and `FSRS-5` / `ReviewLogs` isolation. |

---

## 2. Exact Answers to Phase 1 Audit Questions

### Q1. كيف يتم إنشاء الاختبار حاليًا؟ (How are quizzes currently generated?)
- عبر مسارين منفصلين بدائيين دون خدمة توليد موحدة:
  1. **من مستند (`InteractiveQuizRepository.generateOfflineQuizFromDocument`):** يقرأ أول `6` مقاطع فقط (`limit(6)`, `orderBy(chunkIndex ASC)`) ويحوّلها بقوالب ثابتة (`i % 3`) إلى 3 أنواع فقط (`trueFalse`، `fillBlank`، `shortAnswer`)، ولا يولّد `mcq` أو `matching` أو `ordering`.
  2. **من البطاقات (`_InteractiveQuizTabState._generateFromFlashcards`):** منطق توليد موجود داخل طبقة الواجهة! يقرأ أول 6 بطاقات (`cards.take(6)`) ويحوّلها بـ `i % 3` إلى `mcq` / `trueFalse` / `shortAnswer` فقط دون `fillBlank` / `matching` / `ordering`.
  3. **خدمة الذكاء الاصطناعي (`AiFlashcardGeneratorService`):** منفصلة كليًا عن Interactive Quiz وتولّد مسودات بطاقات فقط، ولا تُستخدم لتوليد أسئلة الاختبارات الموثقة.

### Q2. هل يتم اختيار الأسئلة عشوائيًا أم بصورة ثابتة؟ (Random vs Fixed selection?)
- **ثابتة:** يتم أخذ أول 6 مقاطع (`chunkIndex ASC`) أو أول 6 بطاقات بالترتيب نفسه في كل مرة (`take(6)`). الاختلاف الوحيد هو خلط خيارات MCQ بـ `.shuffle()` عشوائي دون أي تتبع.

### Q3. هل يمكن تكرار الاختبار نفسه؟ (Can the same quiz repeat?)
- **نعم بالكامل:**
  - إعادة توليد اختبار من المصدر نفسه تنتج المجموعة الثابتة نفسها تقريبًا.
  - إعادة فتح اختبار محفوظ تعرض الأسئلة بترتيب `orderIndex ASC` الثابت وبترتيب الخيارات الثابت داخل `payloadJson`.
  - لا توجد بصمة محتوى ولا سجل تعرض للأسئلة.

### Q4. هل تُحفظ إجابات كل سؤال أم النتيجة النهائية فقط؟ (Per-question persistence vs final result?)
- **النتيجة النهائية مجمعة فقط عند الإرسال:** `submitAttempt()` تحفظ ملخص الدرجة ومصفوفة JSON داخل عمود واحد `quiz_attempts.answers_json` فقط عند الضغط على **Submit**.
- لا يوجد جدول مستقل لـ `quiz_attempt_answers` بالحقول المطلوبة (`question_id`, `attempt_id`, `user_answer`, `correct_answer`, `is_correct`, `earned_score`, `answered_at`, `time_spent`, `skipped`).
- لا يوجد حفظ فوري عند إجابة أو تخطي كل سؤال.

### Q5. هل يمكن استعادة اختبار غير مكتمل بعد إغلاق التطبيق؟ (Resume after app close / Force Stop?)
- **لا.** صف `quiz_attempts` يُنشأ فقط لحظة الإرسال النهائي، ولا يملك حقل `status` (`not_started`, `in_progress`, `completed`, `abandoned`) ولا `current_question_index`. كل الإجابات تعيش في `_answers` بالذاكرة المؤقتة وتضيع كليًا عند إغلاق التطبيق أو Force Stop.

### Q6. هل يمكن مراجعة الإجابات السابقة؟ (Review past attempts?)
- **لا من واجهة الاستخدام:** `InteractiveQuizTab` تعرض قائمة الاختبارات (`interactive_quizzes`) فقط ولا يوجد قسم **Quiz History** لعرض المحاولات، ولا شاشة **Quiz Review** لفتح محاولة سابقة ومراجعة السؤال وإجابة المستخدم والإجابة الصحيحة والتفسير والمصدر.

### Q7. هل توجد بيانات كافية لمنع تكرار الأسئلة؟ (Sufficient deduplication data?)
- **لا.** جدول `quiz_questions` يفتقر إلى `canonical_key`، و`content_fingerprint`، و`topic`، ولا يوجد سجل لتتبع الأسئلة التي ظهرت للمستخدم مسبقًا (`quiz_question_exposures` / `quiz_attempt_answers`). كما لا تُحفظ إعدادات الاختبار المختارة (`selection_mode`, `selected_types`, `difficulty`, `source_ids`, `exclude_recent`) ضمن الاختبار أو المحاولة.

---

## 3. Database Impact Assessment & Safe Migration Plan (`v7 → v8`)

### Architectural & Safety Guarantees
- Single SQLite database (`flashcard_quiz_app.sqlite`) via Drift — **no second database created**.
- Zero impact on `decks`, `flashcards`, `fsrs_states`, `review_logs`, `study_sessions`, `backup_records`, or `conversation_documents`.
- Foreign keys (`PRAGMA foreign_keys = ON`) and `WAL` mode preserved.

### Additive Schema Evolution (`schemaVersion = 7 → 8`)
1. **`interactive_quizzes` (additive columns checked via `PRAGMA table_info`):**
   - `source_ids_json` (`TEXT DEFAULT '[]'`)
   - `quiz_config_json` (`TEXT DEFAULT '{}'`)
   - `limited_source_warning` (`TEXT NULL`)
2. **`quiz_questions` (additive columns checked via `PRAGMA table_info`):**
   - `canonical_key` (`TEXT DEFAULT ''`)
   - `content_fingerprint` (`TEXT DEFAULT ''`)
   - `topic` (`TEXT DEFAULT 'General'`)
3. **`quiz_attempts` (additive columns checked via `PRAGMA table_info`):**
   - `status` (`TEXT DEFAULT 'completed'` for legacy rows, `'not_started'` / `'in_progress'` / `'completed'` / `'abandoned'` for new rows)
   - `current_question_index` (`INTEGER DEFAULT 0`)
   - `quiz_config_json` (`TEXT DEFAULT '{}'`)
   - `is_locked` (`INTEGER DEFAULT 0`, backfilled to `1` for existing completed attempts)
   - `updated_at` (`INTEGER DEFAULT 0`, backfilled from `completed_at` or `started_at`)
4. **New table `quiz_attempt_answers`:**
   - `id`, `attempt_id` (`FK -> quiz_attempts ON DELETE CASCADE`), `question_id` (`FK -> quiz_questions ON DELETE CASCADE`), `question_type`, `user_answer_json`, `correct_answer_json`, `is_correct`, `earned_score`, `answered_at`, `time_spent_seconds`, `skipped`, `explanation`, `topic`, `source_title`, `source_locator_json`
   - Unique index on `(attempt_id, question_id)`.
   - Backfilled safely during `v7 → v8` from existing `quiz_attempts.answers_json` + `quiz_questions`.
5. **New table `quiz_question_exposures`:**
   - `id`, `canonical_key`, `content_fingerprint`, `question_type`, `source_id`, `topic`, `last_seen_at`, `seen_count`, `correct_count`, `wrong_count`
   - Tracks cross-attempt exposure cleanly even across multiple generated quizzes without modifying user cards.

---

## 4. Phased Implementation Plan

1. **Database Schema & Migration (`v7 → v8`) + Models:** Update `tables.dart`, `app_database.dart`, regenerate `app_database.g.dart`, extend `quiz_models.dart` (`QuizDifficultyMode`, `QuizTypeSelectionMode`, `QuizSetupConfig`, `QuizAttemptStatus`, `QuizAttemptAnswerRecord`, `QuizAnalyticsSummary`, `QuizGenerationOutcome`), update `SyncDiagnosticsRepository.clearAllLocalData()`.
2. **Question Variation, Anti-Repetition & AI/Offline Generation Engine:** Build cohesive services inside `mobile/lib/features/interactive_quiz/`:
   - `QuizQuestionFingerprint`: canonical key + order/option-shuffle-invariant SHA-256 content fingerprint.
   - `QuizGenerationService`: supports all 6 types, user type control (`single_type` / `multi_type` / `comprehensive`), balanced distribution across selected types, genuine difficulty levels (`easy` / `medium` / `hard` / `mixed` based on structural reasoning, distractor similarity, multi-item sequence/pair complexity, and inference), cross-attempt deduplication + prioritization of unseen items, balanced shuffle of question order & MCQ/matching/ordering options (with preserved canonical correctness!), transparent limited-material/type shortage notices (never silently substituting unselected types!), and grounded AI enhancement via `SecureAiGatewayClient` (`FREE_ONLY_MODE`) verified before acceptance without writing cards or touching `FSRS-5`.
3. **Independent Answer Persistence & Force-Stop Resume:** Update `InteractiveQuizRepository` with `startOrResumeAttempt`, `saveQuestionAnswer` (immediate per-question SQLite upsert + exposure tracking + time spent + skipped status, strictly rejecting edits to `completed` / `isLocked == true` attempts), `abandonAttempt`, `completeAttempt`, and `createAttemptFromExistingQuiz` (creates a new attempt with reshuffled question/option order while keeping prior completed attempts immutable).
4. **Quiz History, Review & Analytics Services:** History listing with config/status/score/date filters, full `QuizReview` loading exact question prompt, user answer, correct answer, status (`Correct`/`Incorrect`), explanation, and source locator, plus isolated analytics (`averageScorePercent`, `bestScorePercent`, `completedCount`, `totalCorrect`, `totalIncorrect`, `performanceByType`, `performanceByTopic`, `timelineTrend`).
5. **UI Upgrades (`InteractiveQuizTab`, `QuizSetupSheet/View`, `QuizRunnerScreen`, `QuizReviewScreen`, `QuizHistoryTab`, `QuizAnalyticsSection`):** Full Arabic RTL & English LTR support, interactive cards for all 6 question types, progress indicator, per-question auto-save + `Skip` + `Finish Quiz` confirmation dialog, immediate recovery banner for in-progress quizzes, History & Review screens, and Analytics dashboard.
6. **Comprehensive SQLite, Integration & Widget Verification (`Phase 7`):** Real SQLite DB tests covering all 12 core scenarios + all 6 type-control scenarios + `v7 → v8` migration integrity + strict `FSRS-5`/`ReviewLogs` zero-mutation proof.
7. **Phase 8 Reports:** Generate all 6 remaining reports under `docs/architecture/final/quiz/`.
