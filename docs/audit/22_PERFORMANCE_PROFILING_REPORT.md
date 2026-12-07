# 22 — تقرير قياس الأداء الفعلي (`Performance Profiling Report — Phase I`)

**تم القياس الفعلي في وضع `--profile` على جهاز Android حقيقي متصل بالـ VM Service وتغذيته بتفاعلات حية عبر `adb shell input`. لم تُستخدم انطباعات بصرية كبديل عن الأرقام.**

---

## 1. مواصفات بيئة القياس

- **الجهاز:** Samsung Galaxy S24 Ultra (`SM-S928B` / `R5CWC4KJJ2F`)
- **نظام التشغيل:** `Android 17` (`SDK 37`)
- **دقة الشاشة والكثافة:** `1440 x 3120` (`600 dpi` / `density = 3.75`)
- **معدلات تحديث الشاشة المدعومة:** `120.0 Hz` (`frame budget = 8.33 ms`)، `80.0 Hz`, `60.0 Hz` (`frame budget = 16.67 ms`)، وغيرها (`renderFrameRate = 120.00001`)
- **إصدار Flutter ووضع البناء:** Flutter `3.41.7` / Dart `3.11.5` — وضع **`--profile`** (`app-profile.apk` بحجم `35.8 MB`)
- **محرك التصيير:** **Impeller (Vulkan Backend)** (`android_context_vk_impeller.cc(62)`)

---

## 2. سيناريوهات التفاعل المقاسة (`profile_collect.dart` عبر Dart VM Service Timeline)

تم تشغيل السيناريوهات التالية متتالية داخل نفس الجلسة الحية (`~10 ثوانٍ` متواصلة):
1. الانتقال إلى تبويب الإحصائيات (`StatisticsTab` مع GLSL `MetaballShaderBanner` ومخطط `fl_chart`) والتمرير عموديًا ذهابًا وإيابًا.
2. الانتقال إلى تبويب الإعدادات (`SettingsTab`) وتبديل `InteractiveThemeSwitch` (`Light <-> Dark`) وسحب `ElasticSlider`.
3. العودة للشاشة الرئيسية ثم فتح جلسة المراجعة (`StudySessionScreen`), كشف الإجابة، وتفعيل `LiquidCopyButton`.

---

## 3. نتائج قياس الإطارات والذاكرة الفعلية

### أزمنة الإطارات (`Animator::BeginFrame` & `GPURasterizer::Draw`)

| المقياس | عدد العينات | المتوسط (`avg`) | `P50` | `P90` | `P95` | `P99` | الأقصى (`max`) | تجاوز `8.33ms` (120Hz) | تجاوز `16.67ms` (60Hz) |
|---|---|---|---|---|---|---|---|---|---|
| **UI Thread (`Animator::BeginFrame`)** | `309` | **`1.74 ms`** | `1.09 ms` | `2.71 ms` | `5.27 ms` | `10.19 ms` | `14.29 ms` | `5` (`1.62%`) | **`0` (`0.00%`)** |
| **Raster / GPU (`GPURasterizer::Draw`)** | `306` | **`3.14 ms`** | `2.44 ms` | `4.92 ms` | `5.19 ms` | `11.97 ms` | `22.33 ms` | `7` (`2.29%`) | **`1` (`0.33%`)** |

### استهلاك الذاكرة (`getMemoryUsage` على Main Isolate)
- **`heapUsed`:** `26.33 MB`
- **`heapCapacity`:** `28.61 MB`
- **`externalUsage`:** `0.05 MB`

### ملاحظات الأحداث العميقة في محرك Impeller Vulkan
- `PipelineVK::Create: 2` و`PipelineCache: 1`: تسببت تهيئة الـ Vulkan pipeline في أول رسم لـ `MetaballShaderBanner` / `BackdropFilter` في ذروة Raster الوحيدة البالغة `22.33 ms` (> `16.67 ms`) عند الإطار الأول فقط، بعدها استقرّ `P95` عند **`5.19 ms`** (داخل ميزانية 120Hz!).
- `Canvas::saveLayer: 1600` خلال `614` مسار تصيير (`~2.6 saveLayer/frame` بسبب `OpticalGlassSurface` `BackdropFilter` وظلال Material).

---

## 4. التحقق عبر المنصات

- **Android الفيزيائي (`SM-S928B`):** **مُتحقق بالكامل (`100%` التزام بميزانية 60Hz على UI و`99.67%` على Raster، مع `97.7%–98.4%` التزام بميزانية 120Hz)**.
- **iOS:** **NOT VERIFIED** — لعدم توفر بيئة macOS / Xcode / iOS device على جهاز Windows الحالي.

---

## 5. توصيات التحسين المستخلصة

1. استبدال `BackdropFilter` المكدّسة داخل `MetaballShaderBanner` بدمج تأثير التضبيب/الزجاجية داخل الشيدر نفسه لتخفيض نداءات `Canvas::saveLayer` على الأجهزة متوسطة الإمكانات.
2. المحافظة على عدم وضع `OpticalGlassSurface` أو `BackdropFilter` داخل صفوف القوائم المتكررة (`ListView`).
