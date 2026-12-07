# 15 — جرد المستودع والمعمارية الفعلية (`Repository & Architecture Inventory — Phase A`)

**التاريخ:** 2026-12-06  
**جذر التطبيق:** `E:/Flashcard Quiz App/mobile`  
**الوثائق المرجعية المفحوصة:** `docs/01_*.md` – `docs/03_*.md`، `docs/audit/00` – `15`، `pubspec.yaml`

---

## 1. الهيكل العام وخريطة التنقل

- **نقطة الدخول:** `mobile/lib/main.dart` تهيئ `SharedPreferences` وتُغلف `FlashcardQuizApp` داخل `ProviderScope`.
- **غلاف التنقل (`AppShell` في `mobile/lib/app/app.dart`):**
  - `IndexedStack` يحفظ حالة التبويبات الأربعة دون إعادة بناء:
    1. `StudyHomeTab` (`navStudy`)
    2. `DecksTab` (`navDecks`)
    3. `StatisticsTab` (`navStats`)
    4. `SettingsTab` (`navSettings`)
  - شاشات فرعية تُدفع عبر `MaterialPageRoute`:
    - `FlashcardFormScreen` (إضافة/تعديل بطاقة)
    - `StudySessionScreen` (وضع `StudySessionMode.linear` أو `StudySessionMode.fsrsDue`)
    - `DeckDetailScreen` (عرض ودراسة مجموعة محددة أو غير المصنفة `deckId = ''`)

---

## 2. جرد الشاشات الفعلي

| الشاشة | المسار | نوع Stateful/Riverpod | الغرض |
|---|---|---|---|
| `AppShell` | `mobile/lib/app/app.dart` | `StatefulWidget` | شريط التنقل السفلي و`IndexedStack` |
| `StudyHomeTab` | `mobile/lib/features/flashcards/presentation/study_home_tab.dart` | `ConsumerStatefulWidget` | البحث، التصفية، الترتيب، قائمة البطاقات، إطلاق الدراسة |
| `FlashcardFormScreen` | `mobile/lib/features/flashcards/presentation/flashcard_form_screen.dart` | `ConsumerStatefulWidget` | نموذج إنشاء/تعديل البطاقة مع `PopScope` وإرفاق الصور والصوت |
| `StudySessionScreen` | `mobile/lib/features/study/presentation/study_session_screen.dart` | `ConsumerStatefulWidget` | الدراسة الخطية (`Previous`/`Next` + `Show/Hide Answer`) ومراجعة FSRS-5 |
| `DecksTab` | `mobile/lib/features/decks/presentation/decks_tab.dart` | `ConsumerWidget` | استعراض المجموعات، إنشاء/تعديل/حذف، غير المصنفة |
| `DeckDetailScreen` | `mobile/lib/features/decks/presentation/decks_tab.dart` | `ConsumerWidget` | دراسة وبطاقات مجموعة محددة |
| `StatisticsTab` | `mobile/lib/features/statistics/presentation/statistics_tab.dart` | `ConsumerWidget` | مؤشرات KPI، مخطط 14 يومًا (`fl_chart`)، توزيع التقييمات |
| `SettingsTab` | `mobile/lib/features/settings/presentation/settings_tab.dart` | `ConsumerStatefulWidget` | اللغة RTL/LTR، المظهر Dark/Light/System، FSRS، Google Drive وJSON/ZIP، مسح البيانات |

---

## 3. جرد المكونات القابلة لإعادة الاستخدام (`Widgets`)

- **الوسائط (`card_media_widgets.dart`):** `CardImagePreview`، `CardAudioPlayer`.
- **الهياكل والتأثيرات الانتقالية (`core/widgets/`):**
  - `shimmer_skeleton.dart`: `ShimmerEffect`، `SkeletonBox`، `SkeletonLine`، `SkeletonCircle`.
  - `app_skeletons.dart`: `StudyHomeCardsSkeleton`، `DecksListSkeleton`، `DeckDetailSkeleton`، `StudySessionSkeleton`، `StatisticsSkeleton`.
- **مكونات الحركة والرسوميات (`core/motion/`):**
  - `motion_physics.dart`: `AppSprings`، `MotionPreferences`، `SdfMath2D`.
  - `optical_glass.dart`: `OpticalGlassSurface`، `MetaballShaderBanner`، `_MetaballBackdropPainter`.
  - `liquid_copy_button.dart`: `LiquidCopyButton`، `_LiquidCopyPainter`.
  - `hold_to_delete_button.dart`: `HoldToDeleteButton`، `_HoldProgressPainter`.
  - `slide_to_confirm.dart`: `SlideToConfirm`.
  - `voice_note_visualizer.dart`: `VoiceNoteVisualizer`، `_VoiceWavePainter`.
  - `elastic_slider.dart`: `ElasticSlider`، `_ElasticSliderPainter`.
  - `share_bloom_button.dart`: `ShareBloomButton`، `_ShareBloomPainter`.
  - `live_search_bar.dart`: `LiveSearchBar`.
  - `animated_stepper.dart`: `AnimatedStepper`، `_StepperTrackPainter`.
  - `interactive_theme_switch.dart`: `InteractiveThemeSwitch`، `_ThemePillThumb`، `_SunMoonPainter`.

---

## 4. الخدمات والمستودعات وقاعدة البيانات

- **قاعدة البيانات (`mobile/lib/core/database/`):**
  - `app_database.dart`: `AppDatabase` (`schemaVersion => 2`، `onCreate` + `onUpgrade` يتحقق من `PRAGMA table_info(decks)` + 5 فهارس).
  - `tables.dart`: الجداول العشرة (`Decks`, `Flashcards`, `CardMediaItems`, `FsrsStates`, `ReviewLogs`, `StudySessions`, `UserPreferences`, `SyncOutbox`, `SyncCursors`, `BackupRecords`).
  - `outbox_helper.dart`: `enqueueOutboxEvent` داخل نفس المعاملة.
- **المستودعات والخدمات:**
  - `FlashcardRepository` (`flashcard_repository.dart`)
  - `DeckRepository` (`deck_repository.dart`)
  - `StudyRepository` (`study_repository.dart`)
  - `StatisticsRepository` (`statistics_repository.dart`)
  - `SettingsRepository` (`settings_repository.dart`)
  - `MediaStorageService` (`media_storage_service.dart`)
  - `BackupService` (`backup_service.dart`) و`GoogleDriveBackupService` (`google_drive_backup_service.dart`)
  - `SyncDiagnosticsRepository` (`sync_diagnostics_repository.dart`)
  - `Fsrs5Engine` (`fsrs5_engine.dart`) عبر `SpacedRepetitionEngine`

---

## 5. إدارة الحالة (`mobile/lib/app/providers.dart`)

- **مزودات التبعيات:** `sharedPreferencesProvider`, `appDatabaseProvider`, `mediaStorageServiceProvider`, `spacedRepetitionEngineProvider`, `deckRepositoryProvider`, `flashcardRepositoryProvider`, `studyRepositoryProvider`, `statisticsRepositoryProvider`, `settingsRepositoryProvider`, `backupServiceProvider`, `syncDiagnosticsRepositoryProvider`, `googleDriveBackupServiceProvider`.
- **متحكمات الحالة (`StateNotifierProvider`):** `googleAccountControllerProvider` (`GoogleAccountController`), `settingsControllerProvider` (`SettingsController`).
- **فلاتر الواجهة (`StateProvider`):** `searchQueryProvider`, `selectedDeckFilterProvider`, `cardStatusFilterProvider`, `cardSortOrderProvider`.
- **تدفقات البيانات (`StreamProvider`):** `decksStreamProvider`, `uncategorizedCountProvider`, `uncategorizedDueCountProvider`, `filteredFlashcardsProvider`, `statisticsSummaryProvider`, `pendingOutboxCountProvider`.

---

## 6. السمات والترجمة والاختبارات والشيدرز

- **السمات:** `AppTheme.light()`, `AppTheme.dark()`, `AppSemanticColors`, `SkeletonTheme`, `AppThemeContextExtension` (`mobile/lib/core/theme/app_theme.dart`).
- **الترجمة (`l10n.yaml` + `app_en.arb` / `app_ar.arb`):** 100+ سلسلة مترجمة بالكامل بالعربية (RTL) والإنجليزية (LTR).
- **GLSL Shader:** `mobile/shaders/metaball_glass.frag`.
- **الاختبارات (`mobile/test/`):**
  - `unit/fsrs5_engine_test.dart` (5 اختبارات)
  - `unit/google_drive_backup_service_test.dart` (2 اختبارات)
  - `unit/repositories_and_backup_test.dart` (10 اختبارات)
  - `widget/app_widget_test.dart` (4 اختبارات)
  - `widget/ui_skeleton_and_theme_test.dart` (5 اختبارات)
  - `widget/motion_components_test.dart` (5 اختبارات)
  - `widget/regression_coverage_test.dart` (5 اختبارات أضيفت في المرحلة K)
- **مناطق غير مختبرة حاليًا أو مقيدة بيئيًا:** التشغيل الصوتي الفعلي على الهاردوير، التدفق الحي لحساب Google Drive مع SHA-1، ومنصة iOS (غير متاحة على بيئة Windows).
