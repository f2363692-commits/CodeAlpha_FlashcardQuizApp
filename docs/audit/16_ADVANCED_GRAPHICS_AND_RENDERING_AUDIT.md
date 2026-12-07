# 16 — تدقيق الرسوميات المتقدمة والتصيير (`Advanced Graphics & Rendering Audit — Phase C`)

**المرجع المفحوص:** `mobile/shaders/metaball_glass.frag`، `mobile/pubspec.yaml`، `mobile/lib/core/motion/`

---

## C1. دوال المسافة الموقّعة ثنائية الأبعاد (`2D Signed Distance Fields — SDF`)

1. **الوجود الفعلي:**
   - **على مستوى GLSL Shader:** دوال `sdCircle(vec2 p, float r)` و`smin(float a, float b, float k)` في `mobile/shaders/metaball_glass.frag:12-19`.
   - **على مستوى Dart (`SdfMath2D`):** `circle(Offset p, Offset center, double radius)` و`smoothMin(double a, double b, double k)` في `mobile/lib/core/motion/motion_physics.dart:56-67`.
2. **الدقة الرياضية:**
   - `sdCircle`: `length(p) - r` صيغة SDF الإقليدية الدقيقة للدائرة.
   - `smin`: يستخدم Polynomial Smooth Minimum القياسي (`h = clamp(0.5 + 0.5*(b-a)/k, 0, 1); mix(b,a,h) - k*h*(1-h)`).
3. **هل الرسم يعتمد فعليًا على SDF؟**
   - **نعم في `MetaballShaderBanner`** (`shaders/metaball_glass.frag:30-42`): يقيّم المسافة الموقّعة لكل بكسل، ثم يحسب `fill = 1.0 - smoothstep(-0.02, 0.04, d)` وهالة الحافة `rim = exp(-abs(d) * 14.0) * 0.55`.
   - **جزئيًا/تقريبيًا في `LiquidCopyButton` (`liquid_copy_button.dart:176-188`):** يستخدم `SdfMath2D.smoothMin` لحساب نصف قطر دائرة الجسر عند المنتصف ثم يرسم 3 `Path.addOval` على Canvas بدل التقييم البكسلي (مناسب للسرعة على زر صغير، ولكنه هجين هندسي وليس تظليلًا بكسليًا كاملًا).
   - **في `InteractiveThemeSwitch` (`interactive_theme_switch.dart:229-236`):** الطرح الدائري للهلال مرسوم بدائرة ثانية بلون `cutoutColor` (بطاقة)، وليس بعملية طرح مسار `PathOperation.difference`؛ مما يقيد إعادة استخدامه على خلفيات مختلفة اللون (**ملاحظة `FND-004`**).

---

## C2. Smooth Minimum (`smin`) ومزج Metaballs

- **الاستمرارية:** دالة `smin` مستمرة من الدرجة $C^1$ في كل من GLSL (`metaball_glass.frag:16`) و`SdfMath2D.smoothMin` (`motion_physics.dart:62`).
- **التصيير GPU مقابل CPU:**
  - داخل `MetaballShaderBanner`: تُصيّر Metaballs الثلاث (`d1, d2, d3`) على **GPU بالكامل** عبر `FragmentProgram` تحت Impeller Vulkan.
  - عند التراجع (`_MetaballBackdropPainter` خطوط 256-281): يرسم دائرتين مموّهتين بـ `MaskFilter.blur` على Canvas؛ وهو تقريب بصري مقبول عند غياب الشيدر مع استهلاك منخفض جدًا.
- **الأداء:** في التتبع الفعلي على `SM-S928B` (Impeller Vulkan)، متوسط زمن Rasterization كامل الشاشة مع `MetaballShaderBanner` كان `3.14 ms` (`p95 = 5.19 ms`).

---

## C3. GLSL Fragment Shaders

- **وجود الملف وتسجيله:**
  - الملف: `mobile/shaders/metaball_glass.frag` (موجود وتم فحصه بالكامل).
  - التسجيل في `mobile/pubspec.yaml:46-47`:
    ```yaml
    shaders:
      - shaders/metaball_glass.frag
    ```
- **التحميل في وقت التشغيل (`optical_glass.dart:112, 134-142`):**
  - يحمّل `ui.FragmentProgram.fromAsset('shaders/metaball_glass.frag')` مع تخزين مؤقت ثابت (`_cachedProgram`) ومصيدة `_loadFailed` داخل `try/catch` بحيث لا تتكرر محاولات التحميل الفاشلة.
  - أثناء البناء (`flutter build apk --debug` و`assembleProfile`), يترجم محرك Flutter الشيدر إلى صيغة Impeller `.iplr` بنجاح دون تحذيرات، وعمل على جهاز Samsung Galaxy Vulkan دون أي خطأ في `logcat`.
  - أثناء اختبارات الويدجت (`FlutterTest`), يفشل `fromAsset` بأمان ويُلتقط في `catch (_)` ليتراجع للرسم عبر Canvas دون تعطل.

---

## C4. Glassmorphism وOptical Glass

- **التنفيذ الفعلي (`OpticalGlassSurface` في `optical_glass.dart:10-80`):**
  - الشفافية: `fillAlpha = opacity ?? (isDark ? 0.72 : 0.80)`.
  - التمويه الخلفي: `BackdropFilter(filter: ui.ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma))`، مع تخطي `BackdropFilter` تلقائيًا عند `blurSigma <= 0.1` أو عند تفعيل `reduceMotion(context)`.
  - المعالجة الضوئية للحواف: تدرج خطي سطحي + حدود `rimColor` مضيئة (`Colors.white.withValues(alpha: 0.72)` فاتح / `0.12` داكن) + ظل ناعم.
- **التمييز الهندسي الصريح (`FND-007`):**
  - `OpticalGlassSurface` يقدّم **Frosted Glassmorphism مع حواف براقة (Specular Border)**؛ ولا يطبّق تشوّه انكسار بصري حقيقي (`Optical Refraction` عبر خريطة UV داخل شيدر)، بينما `MetaballShaderBanner` يجمع خلفية شيدر SDF مضيئة مع `OpticalGlassSurface` فوقها (`blurSigma: 6`).
  - لوحظ عبر بروفايل Impeller وجود `1600` نداء `Canvas::saveLayer` خلال 614 إطارًا أثناء التفاعل، وهو مقبول لأن `MetaballShaderBanner` موضوع فقط في رأس الإحصائيات وبطاقة الإكمال (وليس داخل عناصر القائمة المتكررة).
