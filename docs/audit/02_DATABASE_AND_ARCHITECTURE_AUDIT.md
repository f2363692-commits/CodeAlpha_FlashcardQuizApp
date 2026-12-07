# 02 — تدقيق قاعدة البيانات (SQLite + Drift) والمعمارية

## 1. تدقيق الجداول العشرة في `mobile/lib/core/database/tables.dart`

| الجدول | PK | Foreign Keys & Actions | Nullability / Defaults | الملاحظات والعيوب المكتشفة |
|---|---|---|---|---|
| `decks` | `id` (`TEXT`) | لا يوجد | `userId`, `deletedAt`, `conflictPayload` nullable؛ `revision=1`, `syncStatus='local_only'` | العمود `conflictPayload` أُضيف لاحقًا دون توثيقه في `02_ERD_AND_DATA_MODEL.md` (`DEF-014`) ودون ترقية `schemaVersion` (`DEF-011`). |
| `flashcards` | `id` (`TEXT`) | `deckId -> decks.id` (`ON DELETE SET NULL`) | `deckId`, `userId`, `deletedAt`, `conflictPayload` nullable | يحقق `BR-05` على مستوى المخطط وعلى مستوى المنطق (`DeckRepository.deleteDeck`). |
| `card_media` | `id` (`TEXT`) | `cardId -> flashcards.id` (`ON DELETE CASCADE`) | `remoteKey`, `checksumSha256`, `deletedAt` nullable | الحذف المنطقي للبطاقة (`deleteFlashcard`) لا يُحدّث `card_media.deletedAt` ولا يحذف الملف المحلي (`DEF-008`). |
| `fsrs_states` | `cardId` (`TEXT`) | `cardId -> flashcards.id` (`ON DELETE CASCADE`) | `lastReviewAt` nullable؛ `algorithmVersion='fsrs-5'` | سجل 1:1 لكل بطاقة؛ تُحفظ فيه `algorithmVersion` و`parametersVersion`. |
| `review_logs` | `id` (`TEXT`) | `cardId -> flashcards.id` (`CASCADE`), `sessionId -> study_sessions.id` (`SET NULL`) | `sessionId`, `userId` nullable | نموذج `append-only` مصان في `StudyRepository.recordReview`. |
| `study_sessions` | `id` (`TEXT`) | `deckId -> decks.id` (`SET NULL`) | `deckId`, `endedAt` nullable | إذا خرج المستخدم قبل انتهاء `_loadSession()` أو فشل `dispose()` قد تبقى جلسة بدون `endedAt` (`DEF-010`). |
| `user_preferences` | `key` (`TEXT`) | لا يوجد | `key`, `value`, `updatedAt` required | **جدول غير مستخدم بالكامل (0 قراءة/كتابة)**؛ لأن `SettingsRepository` يعتمد `SharedPreferences` (`DEF-011`). |
| `sync_outbox` | `id` (`TEXT`) | لا يوجد | `nextRetryAt`, `lastError` nullable؛ `status='pending'` | **ينمو بلا حدود** في الإصدار المحلي لعدم وجود مزامنة أو تنظيف دوري (`DEF-011`). |
| `sync_cursors` | `streamName` (`TEXT`) | لا يوجد | `cursorToken`, `updatedAt` required | جدول مخصص للتوسعة السحابية المستقبلية؛ حاليًا فارغ وغير مستخدم. |
| `backup_records` | `id` (`TEXT`) | لا يوجد | جميع الحقول مطلوبة | يسجل عمليات التصدير والاستيراد المحلي؛ لا يسجل نوعًا خاصًا للرفع إلى Google Drive. |

---

## 2. تقييم البنود العشرة المحددة للقاعدة

1. **أنواع الأعمدة:** سليمة (`TEXT` لـ UUID/النصوص، `INTEGER` للطوابع الزمنية UTC بالميلي ثانية، `REAL` لقيم FSRS).
2. **Primary Keys & Foreign Keys:** مفعلة فعليًا عبر `PRAGMA foreign_keys = ON` في `MigrationStrategy.beforeOpen` (`app_database.dart` سطر 32).
3. **ON DELETE / ON UPDATE:** `flashcards.deckId` يستخدم `KeyAction.setNull`، و`fsrs_states`/`card_media`/`review_logs` تستخدم `KeyAction.cascade`.
4. **Unique Constraints:** لا توجد قيود فريدة إضافية غير PKs (لا يمنع تكرار اسم المجموعة — مقبول اختياريًا، لكن لا يوجد فهرس فريد على `sync_outbox.idempotency_key`).
5. **Indexes:** 5 فهارس منشأة في `onCreate`:
   - `idx_flashcards_deck_deleted (deck_id, deleted_at)`
   - `idx_flashcards_updated (updated_at)`
   - `idx_fsrs_due (due_at, state)`
   - `idx_review_logs_card_reviewed (card_id, reviewed_at)`
   - `idx_outbox_status_retry (status, next_retry_at, created_at)`
6. **Nullability & Defaults:** دقيقة ومتسقة مع نموذج البيانات.
7. **Transaction Safety:** جميع عمليات الكتابة المركبة (`createDeck`, `updateDeck`, `deleteDeck`, `createFlashcard`, `updateFlashcard`, `deleteFlashcard`, `recordReview`, `importFromFile`) مغلفة بـ `_db.transaction(...)`.
8. **Database Migrations:** **ضعيف (`DEF-011`)** — لا توجد دالة `onUpgrade` في `AppDatabase.migration`، و`schemaVersion` ما زال `1` رغم إضافة عمود `conflictPayload` لجدول `decks`.
9. **Data Integrity & Reactivity:** **عيب مؤكد (`DEF-005`)**:
   - `FlashcardRepository.watchFlashcards` يراقب `flashcards` فقط؛ ولا يراقب `decks` أو `fsrs_states` أو `card_media`.
   - `DeckRepository.watchDecks` يثبت `DateTime.now()` مرة واحدة عند الاشتراك.
10. **جدولَا `sync_outbox` و`sync_cursors`:**
    - وجودهما مبرر هندسيًا لقابلية التوسع إلى مزامنة سحابية مستقبلية دون كسر بنية Drift، **بشرط** عدم ترك `sync_outbox` يتضخم بلا حد في وضع Offline-Only أو وجود إعداد لتعطيل/تنظيف صفوفه.

---

## 3. تدقيق المعمارية وقابلية التوسع

- **فصل الطبقات:** `Presentation` (Widgets) -> `Application` (Riverpod Providers/Notifiers) -> `Data` (Repositories & Services) -> `Core/Database` (Drift).
- **عدم تسريب SQL/HTTP إلى Widgets:** لا يوجد أي استعلام SQL أو طلب HTTP داخل ملفات `presentation/`. جميع التعاملات تمر عبر المستودعات (`flashcardRepositoryProvider`, `deckRepositoryProvider`, `studyRepositoryProvider`, `statisticsRepositoryProvider`, `backupServiceProvider`, `googleDriveBackupServiceProvider`).
- **ملاحظات قابلية التوسع المستقبلية:**
  - المستودعات الحالية (`DeckRepository`, `FlashcardRepository`, `StudyRepository`) تعتمد مباشرة على `AppDatabase` في constructors بدلاً من واجهات مجرّدة (`abstract interface class`)، غير أن عزلها عبر Riverpod Providers يسهّل إدخال `RemoteDataSource` أو استبدالها في الاختبارات لاحقًا.
  - `SpacedRepetitionEngine` معزولة بواجهة مثالية (`spaced_repetition_engine.dart`).
