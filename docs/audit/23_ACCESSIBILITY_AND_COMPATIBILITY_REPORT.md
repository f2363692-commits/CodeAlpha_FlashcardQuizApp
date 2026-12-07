# 23 — تقرير إتاحة الوصول والتوافق (`Accessibility & Compatibility Report — Phase J`)

---

## 1. فحص دلالات قارئات الشاشة (`Semantics`)

| المكوّن / الشاشة | التنفيذ الفعلي | التقييم |
|---|---|---|
| `ElasticSlider` (`elastic_slider.dart:103-112`) | يعرّف `Semantics(slider: true, label, value, increasedValue, decreasedValue, onIncrease, onDecrease)`. تم تصحيح ثغرة سابقة عندما كان `valueFormatter == null`. | **سليم** |
| `InteractiveThemeSwitch` (`interactive_theme_switch.dart:77-80`) | `Semantics(toggled: widget.value, label: widget.title)` مع هدف نقر بعرض الصف الكامل (`>= 48dp`). | **سليم** |
| `HoldToDeleteButton` (`hold_to_delete_button.dart:113-117`) | `Semantics(button: true, label, onLongPress: _completeAction)` + نقرة فورية مع `accessibleNavigation` / `reduceMotion` + الحد الأدنى `minHeight: 48`. | **سليم** |
| `SlideToConfirm` (`slide_to_confirm.dart:110-114`) | `Semantics(button: true, label, onTap: accessible ? _confirm : null)` بارتفاع `56dp`. **ثغرة تباين مكتشفة (`FND-005`):** أيقونة الإبهام تستخدم `scheme.onError` حتى لو تغيّر `accentColor`. | **جزئي (`FND-005`)** |
| `LiquidCopyButton` و`ShareBloomButton` و`CardAudioPlayer` | جميعها تحوي `Semantics(button: true, label)` وأدوات تلميح (`tooltip`) وتدعم RTL/LTR. | **سليم** |

---

## 2. تفضيلات تقليل الحركة (`Reduced Motion`) وتكبير النص

- جميع المكونات المتحركة الـ 12 (`ShimmerEffect` و`core/motion/*`) تفحص `MediaQuery.maybeDisableAnimationsOf(context) ?? false`.
- **نتيجة الاختبار (`motion_components_test.dart` تحت `MediaQueryData(disableAnimations: true)`):** تتوقف المؤقتات، وتُنفّذ القفزات الفيزيائية فورًا، وتتحول أدوات السحب/الضغط المطول إلى نقرة آمنة دون تعليق `pumpAndSettle()`.
- أزرار Material الأساسية في `AppTheme` مضبوطة بـ `minimumSize: const Size(48, 48)` مع التفاف `Wrap` في شارات البطاقات.

---

## 3. التوافق والتراجع الآمن للشيدرز (`Graceful Fallback & Platform Compatibility`)

- **Android Vulkan/GLES (Impeller):** يشتغل `shaders/metaball_glass.frag` أصيلًا عبر `FragmentProgram.fromAsset` (`SM-S928B`).
- **البيئات غير الداعمة للشيدر (`FlutterTest` أو GPU قديم):** `try/catch` حول `FragmentProgram.fromAsset` وحول `program.fragmentShader()` يتراجع تلقائيًا إلى `_MetaballBackdropPainter` ثنائي الأبعاد على Canvas دون استثناء أو اختفاء المحتوى.
- **منصة iOS:** غير مُتحققة لغياب macOS/Xcode/جهاز iOS عن البيئة الحالية (`NOT VERIFIED`).
