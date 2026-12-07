# 12 — تقرير نظام Skeleton وShimmer الموحّد (`Skeleton & Shimmer System Report`)

**تاريخ الاعتماد:** 2026-12-06  
**المكونات الأساسية:**
- `mobile/lib/core/theme/app_theme.dart` (`SkeletonTheme`)
- `mobile/lib/core/widgets/shimmer_skeleton.dart` (`ShimmerEffect`, `SkeletonBox`, `SkeletonLine`, `SkeletonCircle`)
- `mobile/lib/core/widgets/app_skeletons.dart` (هياكل محاكاة مخصصة لكل شاشة)

---

## 1. تصميم نظام Shimmer وSkeleton وألوانه

### التوزيع اللوني عبر `SkeletonTheme` (`ThemeExtension`):
- **الوضع الفاتح (`SkeletonTheme.light`):**
  - اللون الأساسي (`baseColor`): `Color(0xFFE3E8F0)`
  - لون اللمعان (`highlightColor`): `Color(0xFFF4F6FA)`
- **الوضع الداكن (`SkeletonTheme.dark`):**
  - اللون الأساسي (`baseColor`): `Colors.grey.shade800`
  - لون اللمعان (`highlightColor`): `Colors.grey.shade700`
  - **خلوّ تام من الرمادي الفاتح** لضمان انسجام بصري هادئ فوق سطح البطاقات `#1E2027` والخلفية `#121316`.

### خصائص الحركة (`ShimmerEffect`):
- مدة الدورة: `1450 ms` باستخدام منحنى `Curves.easeInOut` لضمان حركة لمعان ناعمة دون وميض حاد أو سريع.
- دعم اتجاه القراءة التلقائي (`Directionality.of(context) == TextDirection.rtl` / `ltr`) بحيث ينساب التدرج الضوئي مع اتجاه الواجهة العربية والإنجليزية.
- احترام إعداد تقليل الحركة في النظام (`MediaQuery.maybeDisableAnimationsOf(context)`).

---

## 2. مكونات Skeleton المطابقة لهيكل الشاشات الحقيقي

| المكوّن | الشاشة المرتبطة | التوزيع الهيكلي المطابق |
|---|---|---|
| `StudyHomeCardsSkeleton` | `StudyHomeTab` | بطاقات (`Card` بحواف 16dp) تحوي سطري عنوان متفاوتي العرض + أيقونة قائمة + شارتي المجموعة والحالة. |
| `DecksListSkeleton` | `DecksTab` | صفوف بطاقات المجموعات مع صورة دائرية (`SkeletonCircle` 42dp) + اسم ووصف ثنائي الأسطر + أيقونة خيارات. |
| `DeckDetailSkeleton` | `DeckDetailScreen` | صف زري الدراسة العلوية (`Study` / `FSRS`) متبوعًا بقائمة بطاقات المجموعة. |
| `StudySessionSkeleton` | `StudySessionScreen` | شارة المجموعة + عداد التقدم + شريط التقدم العلوي + بطاقة السؤال ومنطقة الوسائط + زر الإجابة + أزرار التنقل/التقييم السفلية. |
| `StatisticsSkeleton` | `StatisticsTab` | عنوان القسم + شبكة `GridView` (2×3) تحاكي 6 بطاقات KPI + بطاقة الرسم البياني بـ 14 عمودًا متدرج الارتفاع + بطاقة توزيع التقييمات الـ 4. |
| `SkeletonBox` مضمّن | `FlashcardFormScreen` و`SettingsTab` | هيكل حقل اختيار المجموعة أثناء التحميل (`height: 54`) وهيكل زر/لوحة Google Sign-In (`height: 44`). |

---

## 3. سياسة العرض ومنع التعارض أثناء التحميل

1. تم استبدال جميع مؤشرات `CircularProgressIndicator` الخاصة بتحميل محتوى الشاشات الرئيسية بهذه الهياكل المخصصة.
2. تم ضبط `skipLoadingOnReload: true` في مزودات Riverpod (`cardsAsync.when`, `decksAsync.when`, `statsAsync.when`) وفي `DeckDetailScreen` (`waiting && !hasData`) بحيث **لا يظهر Skeleton فوق بيانات محملة مسبقًا** أثناء البحث أو الفلترة أو التحديث الخلفي.
3. لم تُضف أي تأخيرات مصطنعة (`Future.delayed`)؛ يزول الـ Skeleton فور صدور البيانات الحقيقية من SQLite/Drift.
4. احتُفظ بمؤشرات تقدم موضعية خفيفة فقط عند الحاجة العملية داخل العمليات النشطة (مثل حالة الحفظ `_isSaving` داخل زر Save أو شريط التقدم عند التصدير/الاستيراد الفعلي `_busyBackup`).
