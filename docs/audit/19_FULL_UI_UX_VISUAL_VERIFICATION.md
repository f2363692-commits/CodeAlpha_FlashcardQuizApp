# 19 — التحقق البصري الكامل للواجهات وتجربة المستخدم (`Full UI/UX Visual Verification — Phase F`)

**بيئة الفحص البصري الحية:** Samsung Galaxy S24 Ultra (`SM-S928B` / `1440x3120` / `Android 17` / Vulkan Impeller) + لقطات شاشة حية محفوظة خارج مساحة العمل + اختبارات Widget للوضعين واللغتين.

---

## 1. مصفوفة الشاشات عبر الفاتح/الداكن واللغتين (RTL / LTR)

| الشاشة | الوضع الفاتح (`ar RTL`) | الوضع الداكن (`ar RTL`) | الإنجليزية (`en LTR`) | التباين، المسافات، الأهداف اللمسية (`>= 48dp`) | الملاحظات المرصودة بصريًا |
|---|---|---|---|---|---|
| `StudyHomeTab` | **مفحوصة بصريًا (`screen_home.png`)** | **مفحوصة بصريًا (`screen_home_dark.png`)** | **اختبار Widget (`app_widget_test.dart`)** | بطاقات واضحة (`borderRadius: 16`, حدود `#DCE3EE` فاتح / `#323642` داكن)، أزرار الدراسة العلوية لا تتراكب، FAB بعيد عن التداخل | **عيب مؤكد `FND-002`:** ظهور شارة `بانتظار المزامنة` تحت البطاقات المحلية رغم إلغاء المزامنة الخادمية. |
| `StudySessionScreen` (Linear & FSRS) | **مفحوصة بصريًا (`screen_study_session.png`)** | **مفحوصة بصريًا (`screen_study_answer_dark.png`)** | **اختبار Widget (`app_widget_test.dart`, `regression_coverage_test.dart`)** | بطاقتا السؤال والإجابة مقروءتان بتباين ممتاز؛ أزرار `Again/Hard/Good/Easy` بحدود ملونة وفواصل مترجمة (`1 د`, `5 د`, `10 د`, `24 ي`) | **عيب مؤكد `FND-001`:** في وضع `fsrsDue` قبل إظهار الإجابة يظهر أسفل الشاشة زرا `السابق` و`التالي` معطلين بدل إخفائهما حتى كشف الإجابة. |
| `DecksTab` | **مفحوصة بصريًا (`screen_stats.png` - تبويب المجموعات)** | **موروث عبر `AppTheme.dark()`** | **اختبار Widget (`regression_coverage_test.dart`)** | أيقونة السهم انعكست صحيحًا في RTL (`arrow_forward_ios`)؛ ارتفاع البطاقة مريح | **عيب مؤكد `FND-009`:** `_showDeckDialog` يتخلص من `TextEditingController` قبل انتهاء حركة إغلاق الحوار. |
| `DeckDetailScreen` | لم تُلتقط لقطة حية (مفحوصة بالكود واختبار Widget) | لم تُلتقط لقطة حية | **اختبار Widget** | زرا `Linear` و`FSRS` بـ `48dp` ومقاس متساوٍ | `DeckDetailSkeleton` يختفي فور ورود التدفق؛ حالة الخطأ وزر إعادة المحاولة موجودان. |
| `StatisticsTab` | **مفحوصة بصريًا (`screen_stats_top.png`, `screen_decks.png`)** | **مفحوصة بصريًا (`screen_stats_dark.png`)** | **اختبار Widget (`regression_coverage_test.dart`)** | شبكة KPI 2×3 متناسقة بدون قص نصي؛ خلفية `MetaballShaderBanner` مرئية بوضوح تحت الزجاج في الفاتح والداكن | **ملاحظة `FND-006`:** تسمية `0` في المحور Y للمخطط (`_ActivityBarChart`) قريبة جدًا من الحافة السفلية/تقتطع جزئيًا. |
| `SettingsTab` | **مفحوصة بصريًا (`screen_settings_light.png`)** | **مفحوصة بصريًا (`screen_settings_dark.png`)** | **اختبار Widget (`ui_skeleton_and_theme_test.dart`)** | مبدل `InteractiveThemeSwitch` (شمس/هلال)، `SegmentedButton` يلتف نظيفًا دون قص، `ElasticSlider` يظهر `86%` | **عيب مؤكد `FND-010`:** الضغط على `Reset All Local Data` لفتح `AlertDialog` يحوي `SlideToConfirm` يفشل تخطيطيًا بسبب `LayoutBuilder` داخل `IntrinsicWidth`. |
| `FlashcardFormScreen` | فحص كود (`flashcard_form_screen.dart`) | فحص كود (`AppTheme.dark()`) | **اختبار Widget (`app_widget_test.dart`, `ui_skeleton_and_theme_test.dart`)** | حقول متعددة الأسطر، أزرار 48dp، حارس `PopScope` للحفظ الآمن | يعمل بشكل سليم في التعديلات غير المحفوظة والتحقق من الحقول. |

---

## 2. خلاصة الاتجاهية (`RTL / LTR`) ولوحة الألوان

- التبديل الفوري بين العربية RTL والإنجليزية LTR يعمل دون تغيير محتوى البطاقة (تم التحقق في `app_widget_test.dart` وعلى الجهاز العربي `SM-S928B`).
- الوضع الداكن لا يستخدم أسود صارخًا بل `#121316` وبطاقات `#1E2027` وحدود `#323642`، مما يعطي راحة بصرية ممتازة في القراءة الليلية (`screen_settings_dark.png`, `screen_study_answer_dark.png`).
- **نقص بيئي:** لم تُلتقط لقطات شاشة يدوية خاصة بوضع الإنجليزية LTR على الهاتف (اكتُفي باختبارات Widget للاتجاه LTR)، كما لم تُختبر شاشة الجهاز اللوحي (`800x1280`) حيًا.
