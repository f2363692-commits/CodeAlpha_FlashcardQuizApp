# 03 — تدقيق خوارزمية FSRS-5 والمقارنة المرجعية

**الملفات المدققة:**
- `mobile/lib/features/spaced_repetition/domain/spaced_repetition_engine.dart`
- `mobile/lib/features/spaced_repetition/domain/fsrs_models.dart`
- `mobile/lib/features/spaced_repetition/domain/fsrs5_engine.dart`
- `mobile/lib/features/study/data/study_repository.dart`
- `mobile/lib/features/study/presentation/study_session_screen.dart`

---

## 1. القيود المنهجية للمقارنة المرجعية

- **عدم توفر مكتبة مرجعية محليًا:** حزمة `fsrs` الرسمية على `pub.dev` و`py-fsrs` غير مثبتتين في بيئة التطوير (و`pub.dev` متعذر الوصول إليه بسبب خطأ TLS/Proxy في البيئة).
- بناءً عليه، تم فحص الصيغ الرياضية في `Fsrs5Engine` مقارنةً بمواصفات **FSRS-5 (19 معاملًا: $w_0 \dots w_{18}$)** الرسمية من `open-spaced-repetition`، وتنفيذ سكريبت تحقق عددي مستقل (`fsrs_verify.dart`) على معادلات التنفيذ المحلي.
- **حكم التطابق:** **لا يُعلن تطابق `Fsrs5Engine` بنسبة 100% مع حزمة `fsrs` الرسمية حتى يتم تشغيل اختبارات مقارنة متقاطعة (Cross-library golden vectors) ومطابقة معالجة مراجعات اليوم نفسه لحالة `Review`.**

---

## 2. فحص المعادلات والمكونات

| المكون | التحقق من الكود (`fsrs5_engine.dart`) | الحالة |
|---|---|---|
| **معاملات W19 الافتراضية** | `FsrsConfig.defaultWeights`: `[0.40255, 1.18385, 3.173, 15.69105, 7.1949, 0.5345, 1.4604, 0.0046, 1.54575, 0.1192, 1.01925, 1.9395, 0.11, 0.29605, 2.2698, 0.2315, 2.9898, 0.51655, 0.6621]` (19 معاملًا). | **مطابق** للأوزان الافتراضية لـ FSRS-5؛ لكن لا يوجد تحقق يمنع تمرير مصفوفة أقل من 19 عنصرًا (`RangeError`). |
| **الثوابت ومنحنى النسيان** | `_decay = -0.5`، `_factor = pow(0.9, -2) - 1 = 19/81 = 0.23456790123456783`، `$R(t,S) = (1 + F \cdot t / S)^{-0.5}$`. | **مطابق**. |
| **Initial Stability ($S_0$)** | `w[rating.value - 1]` مقيد بـ `>= 0.1`. | **مطابق**. |
| **Initial Difficulty ($D_0$)** | `$w_4 - e^{w_5 \cdot (G - 1)} + 1$` مقيد في `[1.0, 10.0]`. | **مطابق**. |
| **Next Difficulty ($D'$)** | Linear Damping `$(10 - D) \cdot \Delta D / 9$` + Mean Reversion نحو `D_0(Easy)` باستخدام `$w_7$`. | **مطابق** لصيغة FSRS-5. |
| **Recall & Forget Stability** | صيغ `$S'_{recall}$` (بما فيها `$w_{15}$` للـ Hard و`$w_{16}$` للـ Easy) و`$S'_{forget}$` مقيد بـ `min(S, max(0.1, newS))`. | **مطابق**. |
| **Same-Day Review (`w17, w18`)** | مطبّق في حالة `Learning / Relearning` عندما `elapsedDays < 1.0` (`_shortTermStability`)، **لكنه غائب تمامًا في حالة `Review`** (`DEF-003`). | **عيب مؤكد (P1)**. |
| **خطوات التعلم/إعادة التعلم** | `learningSteps = [1m, 10m]`، `relearningSteps = [10m]`. `Hard` على بطاقة جديدة يأخذ متوسط الخطوتين (`5.5m`). | **مطابق**، لكن في واجهة `_formatInterval` تظهر ثوابت إنجليزية (`m/h/d`) داخل العربية (`DEF-010`). |
| **ترتيب الفترات (Monotonicity)** | لا يفرض `_nextIntervalDays` شرط `hardInterval <= goodInterval <= easyInterval` عند القيم الصغيرة أو تقريب الأيام. | **فجوة (DEF-003)**. |
| **التواريخ والمناطق الزمنية** | التخزين والتوقيت الحسابي كله بـ `UTC` (`now.toUtc()`, `millisecondsSinceEpoch`). | **سليم**. |
| **ثبات السجل وحالة الجلسة** | `StudyRepository.recordReview` يحفظ ذريًا `fsrs_states` + `review_logs` (`append-only`). **لكن `StudySessionScreen._rateCard(Again)` يعيد إدراج الكائن القديم دون تحديث `fsrsState` (`DEF-002`)!** | **عيب حرج (P1)**. |

---

## 3. جدول المقارنة المرجعية (معادلات FSRS-5 القياسية مقابل التنفيذ الفعلي)

| Test Case | Expected (FSRS-5 Spec) | Actual (`Fsrs5Engine` / `fsrs_verify.dart`) | Difference | Result |
|---|---|---|---|---|
| **New + Again** (`w0`, step 0) | `state=Learning`, `S=0.40255`, `D=7.19490`, `interval=1m` | `state=Learning`, `S=0.40255`, `D=7.19490`, `interval=1m` | `0` | **PASS** |
| **New + Hard** (`w1`, avg step) | `state=Learning`, `S=1.18385`, `D=6.48831`, `interval=5m30s` | `state=Learning`, `S=1.18385`, `D=6.48831`, `interval=5m30s` | `0` | **PASS** |
| **New + Good** (`w2`, step 1) | `state=Learning`, `S=3.173`, `D=5.28243`, `interval=10m` | `state=Learning`, `S=3.173`, `D=5.28243`, `interval=10m` | `0` | **PASS** |
| **New + Easy** (`w3`, instant Review) | `state=Review`, `S=15.69105`, `D=3.22450`, `I(0.9)=16d` | `state=Review`, `S=15.69105`, `D=3.22450`, `I(0.9)=16d` | `0` | **PASS** |
| **New + Good (single-step `[1m]`)** | `state=Review`, `S=3.173`, `I(0.9)=3d` | `state=Review`, `S=3.173`, `I(0.9)=3d` | `0` | **PASS** |
| **Review (after 16d) + Good** | `R=0.89832`, `S=60.70828`, `I(0.9)=61d` | `R=0.89832`, `S=60.70828`, `I(0.9)=61d` | `0` | **PASS** |
| **Review (after 16d) + Again** | `state=Relearning`, `lapses+1`, `S=2.63947`, `interval=10m` | `state=Relearning`, `lapses+1`, `S=2.63947`, `interval=10m` | `0` | **PASS** |
| **Review Same-Day (`t=0d`) + Good** | تطبيق `shortTermStability`: `S=22.08941` | يطبّق `_recallStability` بـ `R=1.0`: `S=15.69105` | `-6.39836` (`-28.97%`) | **FAIL (`DEF-003`)** |
| **Same-Session Re-queue (`Again` -> `Good`)** | إعادة التقييم تستخدم الحالة الجديدة (`Learning, step=0, reps=1`) | `StudySessionScreen` يمرّر الحالة القديمة (`DEF-002`) | حالة `fsrsState` قديمة في الواجهة | **FAIL (`DEF-002`)** |

---

## 4. الاختبارات المرجعية المطلوب إضافتها

1. اختبارات Golden Vectors مقارنةً بمخرجات `open-spaced-repetition/fsrs` (Dart/Python) عند توفر الشبكة.
2. اختبار مراجعة اليوم نفسه في حالة `Review` (`elapsedDays < 1.0`).
3. اختبار التكامل داخل `StudySessionScreen` لتسلسل: `Again` -> إعادة الظهور في نفس الجلسة -> `Good` مع التحقق من `review_logs.state_before == Learning` و`reps == 2`.
4. اختبار التحقق من طول `weights` (`weights.length == 19`).
