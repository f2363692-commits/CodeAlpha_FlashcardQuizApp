# 20 — التحقق من نظام Skeleton وحالات التحميل (`Skeleton & Loading-State Verification — Phase G`)

تم فحص جميع مؤشرات التحميل وحالات الفراغ والخطأ في كامل الشيفرة المصدرية تحت `mobile/lib/`:

---

## 1. قائمة المراجعة الـ 15 نقطة لنظام Skeleton

| # | الشرط المطلوب | الحالة | الدليل من الكود والاختبارات |
|---|---|---|---|
| 1 | تمثيل تحميل مناسب لكل شاشة رئيسية | **مستوفى** | `StudyHomeCardsSkeleton`, `DecksListSkeleton`, `DeckDetailSkeleton`, `StudySessionSkeleton`, `StatisticsSkeleton`. |
| 2 | مطابقة هندسة الـ Skeleton للشاشة الحقيقية | **مستوفى** | تطابق الأعمدة في الشبكة 2×3 ومخطط الـ 14 يومًا، وبطاقة السؤال، وقائمة المجموعات، وبطاقات الدراسة. |
| 3 | أشكال النصوص والبطاقات واقعية | **مستوفى** | سطور `SkeletonLine` بعروض متدرجة (`0.88`, `0.56`, `0.82`, `0.48`) وشارات دائرية ومستطيلة (`Card` بحواف `16dp`). |
| 4 | عناصر وسائط مناسبة | **مستوفى** | `StudySessionSkeleton` يضع حاوية `SkeletonBox(height: 120, borderRadius: 12)` لمنطقة الصورة/الصوت. |
| 5 | عناصر إحصائيات ورسوم بيانية مناسبة | **مستوفى** | `StatisticsSkeleton` يعرض 6 بطاقات + 14 عمود بار (`_barHeights`) + 4 أشرطة توزيع. |
| 6 | ألوان Shimmer تتبع السمة الحالية | **مستوفى** | عبر `Theme.of(context).extension<SkeletonTheme>()`. |
| 7 | الوضع الداكن خالٍ من الرمادي الفاتح | **مستوفى** | `SkeletonTheme.dark`: أساسي `Colors.grey.shade800` ولمعان `Colors.grey.shade700` (مُتحقق في `ui_skeleton_and_theme_test.dart`). |
| 8 | دعم العربية RTL والإنجليزية LTR | **مستوفى** | `ShimmerEffect` يعكس اتجاه التدرج تبعًا لـ `Directionality.of(context)` و`SkeletonLine` يستخدم `AlignmentDirectional.centerStart`. |
| 9 | دعم تقليل الحركة `reduceMotion` | **مستوفى** | `ShimmerEffect`: يفحص `MediaQuery.maybeDisableAnimationsOf(context)` ويعيد `widget.child` ثابتًا بلا متحكم. |
| 10 | عدم وجود أي تأخير مصطنع (`Future.delayed`) | **مستوفى** | بحث كامل في `mobile/lib` أثبت خلوها من أي تأخير مصطنع. |
| 11 | اعتماد الظهور على حالة التحميل الحقيقية | **مستوفى** | يرتبط بـ `.when(loading: ...)` و`_isLoading` و`ConnectionState.waiting`. |
| 12 | بقاء المحتوى الظاهر عند التحديث الخلفي | **مستوفى** | `skipLoadingOnReload: true` مفعّلة في `StudyHomeTab`, `DecksTab`, `StatisticsTab`. |
| 13 | عدم تغطية المحتوى المتاح بالـ Skeleton | **مستوفى** | يفحص `!snapshot.hasData` في `DeckDetailScreen` و`skipLoadingOnReload: true` في مزودات Riverpod. |
| 14 | فصل واضح بين Empty وError وLoading | **مستوفى** | لكل شاشة عرض فراغ (`_EmptyCardsView`, `emptyDecksTitle`, `statsNoReviews`) وعرض خطأ منفصل مع `Retry`. |
| 15 | عمل أزرار إعادة المحاولة `Retry` فعليًا | **مستوفى** | اختُبر `Retry` في `regression_coverage_test.dart` لـ `StatisticsTab` بنجاح من الفشل إلى العرض الكامل. |

---

## 2. فحص بقايا `CircularProgressIndicator` و`LinearProgressIndicator` في كامل `mobile/lib/`

| الملف والسطر | النوع | السياق والاستخدام الفعلي | التقييم |
|---|---|---|---|
| `flashcard_form_screen.dart:357` | `CircularProgressIndicator(strokeWidth: 2)` (`20x20`) | داخل زر `Save` أثناء عملية الحفظ `_isSaving` | **مقبول تمامًا** (مؤشر حفظ موضعي صغير داخل الزر، وليس لمحتوى شاشة). |
| `settings_tab.dart:547` | `LinearProgressIndicator()` | شريط التقدم الموضعي أثناء تصدير/استيراد النسخة الاحتياطية `_busyBackup` | **مقبول تمامًا** (تقدم عملية ملفات نشطة). |
| `statistics_tab.dart:379` | `LinearProgressIndicator(value: ratio)` | شريط التقدم الإحصائي لنسب التقييم (`Again/Hard/Good/Easy`) | **مقبول تمامًا** (مخطط قياس رقمي `Determinate Progress Bar`، وليس مؤشر تحميل). |

**النتيجة:** لا يوجد أي `CircularProgressIndicator` أو `LinearProgressIndicator` يحجب تحميل محتوى شاشة ذات بنية معروفة في كامل التطبيق.
