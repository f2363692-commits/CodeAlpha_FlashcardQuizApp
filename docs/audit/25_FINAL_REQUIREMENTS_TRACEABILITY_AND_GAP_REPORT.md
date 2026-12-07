# 25 — مصفوفة التتبع النهائية والفجوات (`Final Requirements Traceability & Gap Report — Phase B & L`)

**طريقة حساب نسبة الاكتمال الإجمالية:**
- مجموع المتطلبات المستقلة المفحوصة: **`49`** (`7` من CodeAlpha TASK 1 + `22` من تحسينات الخدمات والواجهات والسمات والهياكل + `20` من الرسوميات والحركة والتفاعلات التسعة والأداء).
- استُثني المطلب غير المنطبق (`MI-03: Slide to Pay` -> `NOT APPLICABLE`) ليصبح المقام المنطبق = **`48` مطلبًا**.
- **الوزن المحاسبي:** `IMPLEMENTED = 1.0`, `PARTIAL = 0.5`, `MISSING = 0.0`, `NOT VERIFIED = 0.0`:
  - **IMPLEMENTED:** **`35`**
  - **PARTIAL:** **`12`**
  - **MISSING:** **`0`**
  - **NOT VERIFIED:** **`1`** (`PRF-02` iOS)
  - **NOT APPLICABLE:** **`1`** (`MI-03` Slide to Pay)
  - **نسبة الاكتمال الصارمة (`IMPLEMENTED / Applicable`):** `35 / 48` = **`72.9%`**
  - **نسبة الاكتمال الموزونة (`(35 + 12*0.5) / 48`):** `41.0 / 48` = **`85.4%`**

---

## 1. مصفوفة التتبع الشاملة (49 مطلبًا)

### أ. متطلبات CodeAlpha TASK 1 (`CA-01` – `CA-07`)
*(استُبعدت مهام GitHub وLinkedIn وSubmission Form بأمر المستخدم الصريح)*

| المعرّف | المتطلب | الحالة | الدليل المصدري والبرمجي | الاختبار / التشغيل | العيب / التوصية |
|---|---|---|---|---|---|
| `CA-01` | سؤال في الوجه الأمامي وإجابة في الخلفي | **IMPLEMENTED** | `study_session_screen.dart:380-465` | `app_widget_test.dart`، `screen_study_answer_dark.png` | لا يوجد |
| `CA-02` | زر `Show Answer` يظهر الإجابة | **IMPLEMENTED** | `study_session_screen.dart:415-425` | `app_widget_test.dart`، `screen_study_session.png` | لا يوجد |
| `CA-03` | تنقل `Previous` / `Next` وإخفاء الإجابة وحدود البداية والنهاية | **IMPLEMENTED** | `study_session_screen.dart:108-115, 558-583` | `app_widget_test.dart` (`1 / 2` -> `2 / 2`) | لا يوجد |
| `CA-04` | إضافة بطاقة جديدة مع التحقق | **IMPLEMENTED** | `flashcard_form_screen.dart`، `flashcard_repository.dart:183-258` | `app_widget_test.dart` (`BR-01`)، `repositories_and_backup_test.dart` | لا يوجد |
| `CA-05` | تعديل بطاقة قائمة | **IMPLEMENTED** | `study_home_tab.dart:340-355`، `flashcard_repository.dart:260-351` | `ui_skeleton_and_theme_test.dart` | لا يوجد |
| `CA-06` | حذف بطاقة مع التأكيد | **IMPLEMENTED** | `study_home_tab.dart:502-527`، `study_session_screen.dart:165-203` | `ui_skeleton_and_theme_test.dart`، `regression_coverage_test.dart` | لا يوجد |
| `CA-07` | واجهة بسيطة واضحة + إخفاء الإجابة في الوضع الخطي | **IMPLEMENTED** | `study_session_screen.dart:450-458` | `ui_skeleton_and_theme_test.dart`، لقطات `SM-S928B` | لا يوجد |

---

### ب. متطلبات الخدمات والواجهات والسمات والهياكل (`SRV-*`, `THM-*`, `SKL-*`)

| المعرّف | المتطلب | الحالة | الدليل المصدري والبرمجي | الاختبار / التشغيل | العيب / التوصية |
|---|---|---|---|---|---|
| `SRV-01` | Offline-First SQLite/Drift v2 + `onUpgrade` | **IMPLEMENTED** | `app_database.dart:36-57`, `tables.dart` | `repositories_and_backup_test.dart` (`schemaVersion == 2`) | لا يوجد |
| `SRV-02` | محرك FSRS-5 مع `ReviewLogs` وsame-day | **IMPLEMENTED** | `fsrs5_engine.dart`, `study_repository.dart` | `fsrs5_engine_test.dart` (`5/5`), `app_widget_test.dart` (`DEF-002`) | لا يوجد |
| `SRV-03` | CRUD المجموعات ونقل البطاقات لغير المصنفة عند الحذف | **PARTIAL** | `decks_tab.dart:164-289`, `deck_repository.dart` | `repositories_and_backup_test.dart` (`BR-05`), `regression_coverage_test.dart` | **`FND-009` (P1):** التخلص المبكر من المتحكمات في `_showDeckDialog` |
| `SRV-04` | دراسة مجموعة محددة وحساب الاستحقاق المقيّد | **IMPLEMENTED** | `deck_repository.dart:80-111`, `study_home_tab.dart:52-66` | `repositories_and_backup_test.dart`, `screen_home.png` | لا يوجد |
| `SRV-05` | البحث والفلترة والترتيب ونطاق الجلسة | **PARTIAL** | `flashcard_repository.dart:84-100`, `study_home_tab.dart` | `repositories_and_backup_test.dart`, `ui_skeleton_and_theme_test.dart` | **`FND-003` (P2):** تباين منتصف الليل UTC مقابل المحلي في فلتر `Overdue` |
| `SRV-06` | الإحصائيات الفعلية وتسميات المحور الصحيحة | **PARTIAL** | `statistics_repository.dart`, `statistics_tab.dart:257-295` | `regression_coverage_test.dart`, `screen_stats_top.png` | **`FND-006` (P3):** اقتراب/تزاحم علامة `0` السفلية في المحور Y |
| `SRV-07` | الوسائط المحلية + Magic Bytes + تنظيف الحذف | **PARTIAL** | `media_storage_service.dart:136-188`, `card_media_widgets.dart` | `repositories_and_backup_test.dart` (`DEF-007/008`), `regression_coverage_test.dart` | **`FND-008` (P3):** التشغيل الصوتي الحي غير مختبر على عتاد Android |
| `SRV-08` | تصدير/استيراد JSON وZIP + SHA-256 ومنع Path Traversal | **IMPLEMENTED** | `backup_service.dart:138-450` | `repositories_and_backup_test.dart` (`DEF-001/004`) | لا يوجد |
| `SRV-09` | النسخ الاحتياطي عبر Google Drive (`drive.appdata`) | **PARTIAL** | `google_drive_backup_service.dart` | `google_drive_backup_service_test.dart` (`2/2`) | **`FND-008` (P3):** الرفع الحي يتطلب SHA-1 مسجلًا في Cloud Console |
| `SRV-10` | المسح الكامل للبيانات والوسائط والنسخ وجلسة Google | **PARTIAL** | `sync_diagnostics_repository.dart:65-85`, `settings_tab.dart:248-273` | `repositories_and_backup_test.dart` (نجح), `regression_coverage_test.dart` (**فشل بالواجهة**) | **`FND-010` (P1):** تحطم تخطيط `AlertDialog` المحتوي `SlideToConfirm` |
| `SRV-11` | حماية تجاهل التعديلات `PopScope` وتنظيف المرفقات المؤقتة | **IMPLEMENTED** | `flashcard_form_screen.dart:152-190` | `ui_skeleton_and_theme_test.dart` | لا يوجد |
| `SRV-12` | أمان جلسة الدراسة وتوطين الفواصل وأيقونات RTL | **PARTIAL** | `study_session_screen.dart:205-212, 504-584` | `app_widget_test.dart`, `screen_study_session.png`, `screen_study_answer_dark.png` | **`FND-001` (P2):** ظهور `Previous/Next` معطلين في وضع FSRS قبل كشف الإجابة |
| `SRV-13` | إزالة بقايا عناصر المزامنة الخادمية والمصادقة القديمة | **PARTIAL** | `app_exceptions.dart`, `settings_tab.dart`, `study_home_tab.dart:530-559` | `screen_home.png` (`بانتظار المزامنة`) | **`FND-002` (P2):** `_SyncBadge` ما زال يعرض `"Pending Sync"` تحت البطاقات |
| `SRV-14` | تسمية تطبيق Android النظيفة | **IMPLEMENTED** | `AndroidManifest.xml:4` (`android:label="Flashcard Quiz"`) | التثبيت الفعلي على `SM-S928B` | لا يوجد |
| `THM-01` | الوضع الفاتح وتدرجات الأسطح | **IMPLEMENTED** | `app_theme.dart:140-163` | `screen_home.png`, `screen_settings_light.png` | لا يوجد |
| `THM-02` | الوضع الداكن المتدرج (`#121316` / `#1E2027` / `#323642`) | **IMPLEMENTED** | `app_theme.dart:165-192` | `screen_settings_dark.png`, `screen_study_answer_dark.png` | لا يوجد |
| `THM-03` | تبديل `System / Light / Dark` وحفظه محليًا | **IMPLEMENTED** | `settings_repository.dart`, `settings_tab.dart:325-361` | `ui_skeleton_and_theme_test.dart` (`pref_theme_mode = 'dark'`) | لا يوجد |
| `THM-04` | دعم العربية RTL والإنجليزية LTR | **IMPLEMENTED** | `app_en.arb`, `app_ar.arb`, `app.dart` | `app_widget_test.dart`, جميع اللقطات الحية | لا يوجد |
| `SKL-01` | `SkeletonTheme` بألوان `#E3E8F0`/`#F4F6FA` و`Grey 800/700` | **IMPLEMENTED** | `app_theme.dart:8-44` | `ui_skeleton_and_theme_test.dart` | لا يوجد |
| `SKL-02` | هياكل شاشات مطابقة بلا تأخير مصطنع | **IMPLEMENTED** | `shimmer_skeleton.dart`, `app_skeletons.dart` | `ui_skeleton_and_theme_test.dart`, `regression_coverage_test.dart` | لا يوجد |
| `SKL-03` | بقاء المحتوى عند التحديث وإعادة المحاولة عند الخطأ | **IMPLEMENTED** | `study_home_tab.dart`, `decks_tab.dart`, `statistics_tab.dart` | `regression_coverage_test.dart` (`StatisticsTab Retry`) | لا يوجد |
| `SKL-04` | استبدال مؤشرات تحميل المحتوى بالهياكل | **IMPLEMENTED** | مسح شامل لـ `mobile/lib` (انظر تقرير 20) | تقرير 20 + `ui_skeleton_and_theme_test.dart` | لا يوجد |

---

### ج. متطلبات الرسوميات المتقدمة والحركة والتفاعلات والأداء (`GRF-*`, `MOT-*`, `MI-*`, `PRF-*`)

| المعرّف | المتطلب | الحالة | الدليل المصدري والبرمجي | الاختبار / التشغيل | العيب / التوصية |
|---|---|---|---|---|---|
| `GRF-01` | `2D Signed Distance Fields` | **IMPLEMENTED** | `shaders/metaball_glass.frag:12-19`, `motion_physics.dart:56-67` | `motion_components_test.dart`, `screen_stats_top.png` | لا يوجد |
| `GRF-02` | `Smooth Minimum (smin)` وMetaball Blending | **IMPLEMENTED** | `shaders/metaball_glass.frag:16-35`, `motion_physics.dart:61-65` | `motion_components_test.dart`, `screen_stats_dark.png` | لا يوجد |
| `GRF-03` | `GLSL Fragment Shader` وتسجيله وتراجعه | **IMPLEMENTED** | `pubspec.yaml:46-47`, `optical_glass.dart:112-280` | `assembleProfile` + Vulkan Impeller + fallback في `motion_components_test.dart` | لا يوجد |
| `GRF-04` | `Glassmorphism & Optical Glass` | **PARTIAL** | `optical_glass.dart:10-80` | `screen_stats_top.png`, `profile_collect.dart` | **`FND-007` (P2):** تمويه وتدرج حواف فقط (دون انكسار بصري) و`1600 saveLayer` |
| `MOT-01` | فيزياء الزنبرك (`SpringSimulation`) والحركة المرنة | **IMPLEMENTED** | `motion_physics.dart:8-42` والمكونات التسعة | `motion_components_test.dart` | لا يوجد |
| `MOT-02` | إيماءات فيزيائية وإلغاء آمن وتنظيف `dispose` | **IMPLEMENTED** | `slide_to_confirm.dart`, `hold_to_delete_button.dart`, `elastic_slider.dart` | `motion_components_test.dart` | لا يوجد |
| `MOT-03` | عزل إعادة البناء (`RepaintBoundary` + `repaint:`) | **IMPLEMENTED** | جميع رسامي `CustomPainter` في `core/motion/` و`shimmer_skeleton.dart` | `profile_collect.dart` (`UI avg 1.74ms`, `P95 5.27ms`) | لا يوجد |
| `MOT-04` | دلالات الوصول `Semantics` و`reduceMotion` | **IMPLEMENTED** | `MotionPreferences` + `Semantics` عبر كل المكونات | `motion_components_test.dart` (`disableAnimations: true`) | لا يوجد (`FND-005` بأسفل) |
| `MI-01` | Liquid Copy | **IMPLEMENTED** | `liquid_copy_button.dart` في `StudySessionScreen` | `motion_components_test.dart`, `screen_study_answer_dark.png` | تقريب `Path` مع `smoothMin` بالمنتصف |
| `MI-02` | Hold to Delete | **IMPLEMENTED** | `hold_to_delete_button.dart` في `DecksTab` | `motion_components_test.dart`, `regression_coverage_test.dart` | لا يوجد |
| `MI-03` | Slide to Pay | **NOT APPLICABLE** | لا يوجد دفع أو متجر في تطبيق البطاقات المحلي المجاني | تقييم معماري (Phase E) | استُعيض عنه بـ `SlideToConfirm` للمسح الحساس |
| `MI-10` | Slide to Confirm (`Reset All Local Data`) | **PARTIAL** | `slide_to_confirm.dart`, `settings_tab.dart:248-266` | `motion_components_test.dart` (نجح منفردًا), `regression_coverage_test.dart` (**فشل بالواجهة**) | **`FND-010` (P1)** و**`FND-005` (P2)** |
| `MI-04` | Voice Note Animation | **PARTIAL** | `voice_note_visualizer.dart` في `CardAudioPlayer` | `motion_components_test.dart` (تحت `reduceMotion`), فحص كود | **`FND-008` (P3):** يحتاج تحققًا بملف صوتي حي |
| `MI-05` | Elastic Slider | **IMPLEMENTED** | `elastic_slider.dart` في `SettingsTab` | `motion_components_test.dart`, `screen_settings_light.png` | لا يوجد |
| `MI-06` | Share Bloom | **IMPLEMENTED** | `share_bloom_button.dart` في `StudySessionScreen` | `motion_components_test.dart`, `screen_study_session.png` | لا يوجد |
| `MI-07` | Live Search | **IMPLEMENTED** | `live_search_bar.dart` في `StudyHomeTab` | `ui_skeleton_and_theme_test.dart`, `screen_home.png` | لا يوجد |
| `MI-08` | Animated Stepper | **IMPLEMENTED** | `animated_stepper.dart` في `StudySessionScreen` | `app_widget_test.dart`, `motion_components_test.dart`, `screen_study_session.png` | لا يوجد |
| `MI-09` | Interactive Theme Switch | **PARTIAL** | `interactive_theme_switch.dart` في `SettingsTab` | `ui_skeleton_and_theme_test.dart`, `screen_settings_dark.png` | **`FND-004` (P2):** قناع الهلال مرتبط بلون البطاقة |
| `PRF-01` | قياس الأداء الفعلي على Android | **IMPLEMENTED** | `SM-S928B` `--profile` Impeller Vulkan (`profile_collect.dart`) | `UI p95=5.27ms`, `Raster p95=5.19ms` (`0%` جنيك 60Hz في UI) | لا يوجد |
| `PRF-02` | التحقق على جهاز/محاكي iOS | **NOT VERIFIED** | غير متاح على نظام Windows الحالي | غير منفّذ | يلزم تشغيل على macOS + Xcode |
