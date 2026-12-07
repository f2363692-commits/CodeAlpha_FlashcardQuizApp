# 21 — تدقيق الخدمات وإدارة الحالة وسلامة البيانات (`Services, State & Data Integrity Audit — Phase H`)

**المجال المفحوص:** `app_database.dart`, `tables.dart`, `outbox_helper.dart`, `providers.dart`, `flashcard_repository.dart`, `deck_repository.dart`, `study_repository.dart`, `statistics_repository.dart`, `media_storage_service.dart`, `backup_service.dart`, `google_drive_backup_service.dart`, `sync_diagnostics_repository.dart`, `settings_repository.dart`.

---

## 1. سلامة قاعدة البيانات والترقية (`SQLite + Drift`)

- **إصدار المخطط (`app_database.dart:36-57`):** `schemaVersion => 2`، مع `onUpgrade(from < 2)` تتحقق من `PRAGMA table_info(decks)` لإضافة `conflict_payload` وتعيد التأكد من الفهارس الخمسة (`idx_flashcards_deck_deleted`, `idx_flashcards_updated`, `idx_fsrs_due`, `idx_review_logs_card_reviewed`, `idx_outbox_status_retry`).
- **المفاتيح الأجنبية:** مفعّلة عند الفتح (`PRAGMA foreign_keys = ON` في `beforeOpen`)، مع `KeyAction.setNull` على `flashcards.deckId` (`BR-05`) و`KeyAction.cascade` على `card_media` و`fsrs_states` و`review_logs`.
- **المعاملات الذرية:** جميع عمليات الإنشاء والتعديل والحذف والمراجعة واستيراد النسخ الاحتياطية تنفذ داخل `_db.transaction(...)`.

---

## 2. تدقيق المستودعات والتدفقات التفاعلية (`Riverpod Streams`)

| الخدمة / المستودع | التقييم | الأدلة التفصيلية والملاحظات |
|---|---|---|
| `FlashcardRepository` | **متماسك مع عيب `P2` (`FND-003`)** | `watchFlashcards` تراقب `{flashcards, decks, fsrsStates, cardMediaItems}` فينعكس تعديل المجموعة أو المراجعة أو الوسائط لحظيًا (`DEF-005`)؛ `deleteFlashcard` يوسم `card_media` ويمسح الملفات بعد الالتزام (`DEF-008`). **العيب المكتشف (`FND-003`):** السطر 84 يستخدم `DateTime.utc(...)` بدل منتصف الليل المحلي مما يخالف حساب `StatisticsRepository.computeSummary()` (`line 62`). **ملاحظة `FND-002`:** السطران 210 و296 يكتبان `syncStatus = 'pending'` فتعرض بطاقات الشاشة الرئيسية عبارة `بانتظار المزامنة` بلا خادم فعلي. |
| `DeckRepository` | **سليم** | `watchDecks()` و`watchUncategorizedDueCount()` يحسبان `nowMs` داخل `asyncMap` في كل نبضة وتنتقل البطاقات إلى `deckId = NULL` عند حذف المجموعة. |
| `StudyRepository` | **سليم** | يكتب `fsrs_states`, `review_logs` (append-only), و`study_sessions` داخل معاملة واحدة؛ ويقبل `query`/`filter`/`sort` لنطاق الجلسة. |
| `StatisticsRepository` | **سليم** | يحسب جميع الأرقام والرسوم من الجداول الفعلية وسجلات `review_logs`. |
| `MediaStorageService` | **سليم** | يتحقق من الامتداد، الحجم (`5MB` للصور، `15MB` للصوت)، وتواقيع **Magic Bytes** (`_matchesMagicBytes`) قبل الكتابة على القرص سواء في الاستيراد الفردي أو من ZIP. |
| `BackupService` | **سليم** | يصدر JSON وZIP (`data.json` + `manifest.json` + `media/`), يتحقق قبل الكتابة من SHA-256 وPath Traversal وصحة الحقول قبل تعديل SQLite، ولا يسرب وسائط يتيمة عند اختيار `skip` (`DEF-004`). |
| `GoogleDriveBackupService` | **جزئي ميدانيًا (`FND-008`)** | يرفع ويسترد عبر `drive.appdata` دون Firebase؛ مُختبر بالـ Unit Tests، لكن الاتصال الحي يتطلب تسجيل بصمة SHA-1 في Google Cloud Console. |
| `SyncDiagnosticsRepository` | **سليم في المستودع (`FND-010` في الواجهة)** | `clearAllLocalData()` يفرّغ الجداول العشرة ويمسح `media/` و`backups/` (`DEF-013`). استدعاؤه من `SettingsTab` معاق تخطيطيًا بسبب `SlideToConfirm` داخل `AlertDialog`. |

---

## 3. دورة حياة الاشتراكات والتخلص (`Disposal`)

- مزودات `StreamProvider` في `providers.dart` مدارة بدورة حياة Riverpod التلقائية، ومزود `appDatabaseProvider` يغلق الاتصال عبر `ref.onDispose(db.close)`.
- `StudySessionScreen` يحرس `_disposed` قبل وبعد `loadStudyCards` و`startSession`، وينهي الجلسة عند الخروج.
- **العيب الحرج المكتشف (`FND-009`):** `DecksTab._showDeckDialog` يتخلص يدويًا من `nameCtrl` و`descCtrl` فور انتهاء `showDialog` بينما نافذة الحوار لا تزال في مرحلة الإغلاق.
