# 15 — تقرير معمارية الحركة والرسوميات المخصّصة والمكوّنات القابلة لإعادة الاستخدام (`Motion & Custom Graphics Architecture Report`)

**تاريخ الاعتماد:** 2026-12-06  
**حزمة المكوّنات:** `mobile/lib/core/motion/`  
**الشيدر المضمّن:** `mobile/shaders/metaball_glass.frag` (مُصرّح به في `mobile/pubspec.yaml` ضمن `flutter.shaders`)

---

## 1. تقييم المعمارية والفرص التفاعلية المطبّقة

تم اختيار كل تقنية رسوميات أو حركة فيفرع واحد فقط حيث تخدم تجربة التعلم وتمنع الأخطاء دون التضحية بسرعة التطبيق أو وضوح متطلبات **CodeAlpha TASK 1**:

| التقنية / النمط المطلوب | المكوّن القابل لإعادة الاستخدام | موضع التكامل الفعلي في التطبيق | المبرر العملي والأداء |
|---|---|---|---|
| **GLSL Fragment Shader + 2D SDF (`smin`) + Optical Glassmorphism** | `MetaballShaderBanner`, `OpticalGlassSurface` | بطاقة إتمام الجلسة في `StudySessionScreen` ورأس نظرة عامة في `StatisticsTab` | يعرض تدرج `sdCircle` + `smin` عبر `FragmentProgram` على GPU مع خط تراجع Canvas (`_MetaballBackdropPainter`)؛ ويعمل افتراضيًا بنبضة دخول واحدة (`continuous: false`) لتوفير البطارية ودورات الـ GPU أثناء القراءة الساكنة. |
| **1. Liquid Copy** (`2D SDF smin + SpringSimulation`) | `LiquidCopyButton` | رأسي السؤال والإجابة في `StudySessionScreen` | يمتد بقطرة ميتا-بول عبر `SdfMath2D.smoothMin` عند النسخ إلى الحافظة، مع تحول إلى شارة تأكيد وإعادة ضبط تلقائية. |
| **2. Hold to Delete** (حلقة شريطية + Spring Recoil) | `HoldToDeleteButton` | حوار تأكيد حذف المجموعة في `DecksTab._confirmDeleteDeck` | يمنع الحذف العرضي للمجموعات عبر تتبع الضغط المستمر وارتداد فوري عند الإفلات المبكر. |
| **3. Slide to Confirm** (سحب فيزيائي + Spring Snap-back) | `SlideToConfirm` | حوار مسح جميع البيانات المحلية في `SettingsTab._confirmClearAll` | يحمي قاعدة البيانات المحلية وملفات الوسائط من المسح العرضي بنقرة واحدة مع دعم كامل للاتجاه من اليمين لليسار (RTL). |
| **4. Voice Note Animation** (`CustomPainter` متعدد الأعمدة) | `VoiceNoteVisualizer` | مشغّل الصوت `CardAudioPlayer` | يحرّك موجات صوتية سلسة أثناء التشغيل داخل `RepaintBoundary` دون إعادة بناء شجرة المشغل، ويتخامد إلى أعمدة هادئة عند التوقف. |
| **5. Elastic Slider** (تمدد مطاطي للحواف + `SpringSimulation`) | `ElasticSlider` | شريط الاحتفاظ المستهدف `desiredRetention` في `SettingsTab` | يقدّم مطاطية حافة مع ارتداد زنبركي ومحاذاة خطوات مضبوطة (`divisions: 22`) وإجراءات دلالات الوصول (`increase`/`decrease`). |
| **6. Share Bloom** (تفتّح شعاعي `CustomPainter`) | `ShareBloomButton` | زر مشاركة البطاقة في شريط تطبيق `StudySessionScreen` | يطلق بتلات شعاعية فيزيائية حول أيقونة المشاركة بالتوازي مع `SharePlus`. |
| **7. Live Search** (توهج تركيز + شارة عداد النتائج) | `LiveSearchBar` | شريط البحث الحي في `StudyHomeTab` | يغلف `TextField` بتوهج بؤري ديناميكي وعداد نتائج متغيّر حيًا أثناء الكتابة مع الحفاظ على متحكم البحث والمزودات. |
| **8. Animated Stepper** (تقدم بزنبرك مخمّد) | `AnimatedStepper` | شريط التقدم أعلى `StudySessionScreen` | ينعّم انتقال نسبة التقدم `1 / N` عبر `AppSprings.snappy` ويدعم اتجاه RTL وفواصل الخطوات للبطاقات القليلة. |
| **9. Interactive Theme Switch** (تحول شمس/هلال `SDF`) | `InteractiveThemeSwitch` | تبديل **Dark Mode** في `SettingsTab` | يحوّل الشمس ذات الأشعة الثمانية إلى هلال مقطوع هندسيًا عبر دائرتين مع حركة زنبركية هادئة (`AppSprings.gentle`). |

---

## 2. دليل تكوين المكوّنات القابلة لإعادة الاستخدام (`API Configuration`)

### 2.1 `AppSprings` و`SdfMath2D` ([motion_physics.dart](file:///E:/Flashcard%20Quiz%20App/mobile/lib/core/motion/motion_physics.dart))
- `AppSprings.snappy`: `mass: 1.0, stiffness: 420.0, damping: 26.0`
- `AppSprings.gentle`: `mass: 1.0, stiffness: 240.0, damping: 22.0`
- `AppSprings.elastic`: `mass: 1.0, stiffness: 300.0, damping: 14.0`
- `MotionPreferences.reduceMotion(context)` و`MotionPreferences.accessibleNavigation(context)` لفحص `MediaQuery.maybeDisableAnimationsOf` و`maybeAccessibleNavigationOf`.
- `SdfMath2D.circle(Offset p, Offset center, double radius)` و`SdfMath2D.smoothMin(double a, double b, double k)`.

### 2.2 `OpticalGlassSurface` و`MetaballShaderBanner` ([optical_glass.dart](file:///E:/Flashcard%20Quiz%20App/mobile/lib/core/motion/optical_glass.dart))
- `OpticalGlassSurface`: المعاملات (`borderRadius = 16`, `blurSigma = 12`, `opacity`, `borderColor`, `padding`). يتجاوز `BackdropFilter` تلقائيًا عند `blurSigma <= 0.1` أو تفعيل تقليل الحركة.
- `MetaballShaderBanner`: المعاملات (`borderRadius = 20`, `padding`, `height`, `enableShader = true`, `continuous = false`). يحمّل `shaders/metaball_glass.frag` مع تخزين مؤقت للبرنامج `FragmentProgram` وتراجع سلس إلى رسم Canvas ثنائي الأبعاد عند عدم التوفر.

### 2.3 المكوّنات التفاعلية في `lib/core/motion/`
- `LiquidCopyButton`: `textToCopy`, `copyLabel`, `copiedLabel`, `resetDelay` (`1600 ms`), `onCopied`.
- `HoldToDeleteButton`: `label`, `onConfirmed`, `holdDuration` (`900 ms`), `color`.
- `SlideToConfirm`: `label`, `confirmedLabel`, `onConfirmed`, `confirmThreshold` (`0.82`), `accentColor`.
- `VoiceNoteVisualizer`: `isPlaying`, `barCount` (`24`), `height` (`24`), `activeColor`, `inactiveColor`.
- `ElasticSlider`: `value`, `min`, `max`, `onChanged`, `divisions`, `semanticLabel`, `valueFormatter`.
- `ShareBloomButton`: `tooltip`, `onPressed`, `petalCount` (`6`).
- `LiveSearchBar`: `controller`, `hintText`, `query`, `onChanged`, `onClear`, `matchCount`, `matchCountLabel`.
- `AnimatedStepper`: `currentStep`, `totalSteps`, `leading`.
- `InteractiveThemeSwitch`: `value`, `title`, `subtitle`, `onChanged`.

---

## 3. تحسين الأداء وتقليل إعادة البناء والوصولية

1. **عزل الطبقات (`RepaintBoundary` + `CustomPainter(repaint: animation)`):** جميع الرسوميات المتحركة تمرّر كائنات `Animation<double>` مباشرة إلى `CustomPainter`؛ بالتالي لا يُعاد بناء شجرة الـ `Widget` على كل إطار (`60 FPS` مستهدف دون إهدار CPU).
2. **احترام إتاحة الوصول (`Accessibility & Reduce Motion`):**
   - عند تفعيل `disableAnimations`، تتوقف الحلقات وتنتقل الحالات إلى وضعها النهائي فورًا، وتتحول أدوات السحب/الضغط المطول (`SlideToConfirm`, `HoldToDeleteButton`) إلى إجراءات نقر/دلالات مباشرة (`Semantics`).
   - تم توفير خصائص `Semantics` واضحة بما فيها `slider`, `value`, `increasedValue`, `decreasedValue`, `toggled`, `button`.
3. **التراجع الآمن (`Fallback`):** يمتلك `MetaballShaderBanner` مسار Canvas احتياطي مطابقًا تلقائيًا إذا لم يدعم الجهاز أو بيئة الاختبار `FragmentProgram`.

---

## 4. نتائج الاختبار والتحقق على الجهاز الحقيقي

- **`dart analyze`:** `No issues found!`.
- **`flutter test --no-pub --reporter expanded`:** **نجاح 31 / 31 اختبارًا** (شاملة 5 اختبارات مخصصة جديدة في [motion_components_test.dart](file:///E:/Flashcard%20Quiz%20App/mobile/test/widget/motion_components_test.dart) تغطي `SdfMath2D`, `LiquidCopyButton`, `HoldToDeleteButton`, `SlideToConfirm` في LTR وRTL، `ElasticSlider`, `VoiceNoteVisualizer`, `ShareBloomButton`, `AnimatedStepper`, `InteractiveThemeSwitch`, و`MetaballShaderBanner` تحت `disableAnimations: true` وفحوص `Semantics`).
- **`flutter build apk --debug --no-pub`:** نجح مع تجميع شيدر `shaders/metaball_glass.frag` في `30.1s`.
- **الجهاز الفعلي (`Android`):** تم التثبيت والتشغيل بنجاح على Samsung Galaxy **`R5CWC4KJJ2F` (`SM_S928B`)** (`PID=21351`, `mCurrentFocus=MainActivity`، دون أي استثناءات في `logcat`).
  - *ملاحظة منهجية:* قياس `adb shell dumpsys gfxinfo` يقيس إطارات نافذة Android View (`0` بعد التهيئة لأن Flutter يرسم عبر Impeller `SurfaceView`)، بينما لم يتم الاختبار على جهاز iOS لعدم توفر بيئة macOS/Xcode على جهاز Windows الحالي.
