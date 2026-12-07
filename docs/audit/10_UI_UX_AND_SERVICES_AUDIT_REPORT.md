# 10 — تقرير التدقيق الشامل لواجهات المستخدم والخدمات (`Full UI/UX & Services Audit`)

**المشروع:** Flashcard Quiz App (`E:/Flashcard Quiz App/mobile`)  
**المعمارية المعتمدة:** Flutter Only (Offline-First: SQLite + Drift `schemaVersion = 2`, Riverpod, FSRS-5, Local Media, JSON/ZIP & Google Drive AppData Backup)  
**المرجع:** `App Development Tasks & Instructions — CodeAlpha M1.pdf` (TASK 1) + الوثيقة المرجعية والتوسعات المعتمدة

---

## 1. نطاق المراجعة الشاملة

تمت مراجعة جميع طبقات التطبيق من قاعدة البيانات والخدمات والمستودعات حتى الشاشات والمكونات المشتركة والسمات والترجمة:

1. **الشاشات والواجهات (UI Screens):**
   - `StudyHomeTab` (`lib/features/flashcards/presentation/study_home_tab.dart`)
   - `FlashcardFormScreen` (`lib/features/flashcards/presentation/flashcard_form_screen.dart`)
   - `StudySessionScreen` (`lib/features/study/presentation/study_session_screen.dart`)
   - `DecksTab` و`DeckDetailScreen` (`lib/features/decks/presentation/decks_tab.dart`)
   - `StatisticsTab` (`lib/features/statistics/presentation/statistics_tab.dart`)
   - `SettingsTab` (`lib/features/settings/presentation/settings_tab.dart`)
   - `CardImagePreview` و`CardAudioPlayer` (`lib/features/media/presentation/card_media_widgets.dart`)

2. **الخدمات والمستودعات وقواعد البيانات:**
   - `AppDatabase` (`lib/core/database/app_database.dart`)
   - `MediaStorageService` (`lib/features/media/data/media_storage_service.dart`)
   - `FlashcardRepository` (`lib/features/flashcards/data/flashcard_repository.dart`)
   - `DeckRepository` (`lib/features/decks/data/deck_repository.dart`)
   - `StudyRepository` (`lib/features/study/data/study_repository.dart`)
   - `SyncDiagnosticsRepository` (`lib/features/sync/data/sync_diagnostics_repository.dart`)
   - `BackupService` و`GoogleDriveBackupService` (`lib/features/backup/data/`)
   - `SettingsRepository` (`lib/features/settings/data/settings_repository.dart`)
   - `app_exceptions.dart` (`lib/core/errors/app_exceptions.dart`) و`AndroidManifest.xml`

---

## 2. نتائج التدقيق الميداني (Findings Summary)

| المعرّف | التصنيف | الملاحظة المؤكدة قبل التحسين | الملف / الموقع |
|---|---|---|---|
| `DEF-007` | Security / Media | `MediaStorageService` كان يكتفي بفحص امتداد الملف وحجمه دون فحص تواقيع البايتات السحرية (Magic Bytes). | `media_storage_service.dart` |
| `DEF-008` | Data Hygiene / UX | حذف البطاقة في `FlashcardRepository.deleteFlashcard` لم ينظف صفوف `card_media` أو ملفات القرص، ونموذج `FlashcardFormScreen` افتقر إلى `PopScope` لتنظيف المرفقات المؤقتة عند زر الرجوع. | `flashcard_repository.dart`, `flashcard_form_screen.dart` |
| `DEF-009` | UI / State Sync | حقل البحث في `StudyHomeTab` بدون `TextEditingController` فكان يتأخر عن مزامنة زر مسح الفلاتر، وشارة البطاقات المجدولة كانت تعرض `All`، والعداد `dueCount` كان عامًا بدل تقييده بالمجموعة المختارة، والنقر على البطاقة تجاهل الفلاتر النشطة. | `study_home_tab.dart`, `deck_repository.dart` |
| `DEF-010` | Study UX / RTL / L10n | أزرار السابق/التالي كانت تستخدم أيقونات ثابتة غير عاكسة للاتجاه (`chevron_left/right`)، والفواصل الزمنية لـ FSRS استخدمت لاحقات إنجليزية ثابتة، وإغلاق الشاشة أثناء التحميل لم يحرس `_disposed`، وحذف آخر بطاقة بعد المراجعة لم يُنهِ الجلسة. | `study_session_screen.dart` |
| `DEF-011` | Database Migration | `AppDatabase.schemaVersion` كان `1` بدون `onUpgrade` صريح يضمن عمود `decks.conflict_payload` والفهارس عند الترقية. | `app_database.dart` |
| `DEF-012` | Media / Charts Performance | `CardImagePreview.build()` نفّذ `file.existsSync()` تزامنيًا داخل البناء، و`CardAudioPlayer` افتقر للاشتراك في `onPlayerComplete`، ومحور Y في الرسم البياني سمح بأرقام كسرية. | `card_media_widgets.dart`, `statistics_tab.dart` |
| `DEF-013` | Privacy / Wipe Scope | `clearAllLocalData()` حذف الجداول و`media/` لكنه لم يمسح مجلد `backups/` ولم يقطع جلسة Google Sign-In. | `sync_diagnostics_repository.dart`, `settings_tab.dart` |
| `DEF-014` | Documentation Drift | وثائق `01` و`02` احتوت إشارات لـ Laravel و`REST API` رغم اعتماد معمارية Flutter-Only + Google Drive. | `docs/01_*.md`, `docs/02_*.md` |
| `DEF-015` | Android Metadata | `android:label` في `AndroidManifest.xml` كان معرف الحزمة الخام `flashcard_quiz_app` بدل `Flashcard Quiz`. | `AndroidManifest.xml` |
| `DEF-017` | UX Copy / Dead Code | بقاء `AuthException` الميتة في `app_exceptions.dart`، وعرض بطاقة تشخيص "Pending Sync Outbox" رغم أن التطبيق محلي بالكامل. | `app_exceptions.dart`, `settings_tab.dart` |
| `DEF-018` | Loading & Theme Polish | استخدام `CircularProgressIndicator` / `LinearProgressIndicator` في تحميل الشاشات الرئيسية وغياب مفتاح Dark Mode مباشر ونظام Skeleton موحد. | `study_home_tab.dart`, `decks_tab.dart`, `statistics_tab.dart`, `app_theme.dart` |
