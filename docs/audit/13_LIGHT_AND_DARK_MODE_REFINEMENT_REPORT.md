# 13 — تقرير تحسين الوضع الفاتح والداكن (`Light & Dark Mode Refinement Report`)

**تاريخ الاعتماد:** 2026-12-06  
**الملفات المعدّلة:**
- `mobile/lib/core/theme/app_theme.dart` (`AppTheme`, `AppSemanticColors`, `SkeletonTheme`, `AppThemeContextExtension`)
- `mobile/lib/features/settings/presentation/settings_tab.dart`
- `mobile/lib/features/flashcards/presentation/study_home_tab.dart`
- `mobile/lib/features/study/presentation/study_session_screen.dart`
- `mobile/lib/features/statistics/presentation/statistics_tab.dart`

---

## 1. لوحة الألوان المتدرجة (`Color Hierarchy`)

### الوضع الفاتح (`AppTheme.light()`)
- خلفية الشاشة (`scaffoldBackgroundColor`): `#F6F8FB`
- خلفية الشريط العلوي والتنقل (`appBarBg` / `navBg`): `#FFFFFF`
- خلفية البطاقات والحوارات (`cardBg`): `#FFFFFF` مع حدود لطيفة `AppSemanticColors.light.subtleBorder` (`#DCE3EE`)
- السطح المرتفع الثانوي والحاويات (`elevatedSurface` / حقول الإدخال): `#F0F4FA` / `#F3F6FA`
- النص الثانوي (`mutedText`): `#5A6577`

### الوضع الداكن (`AppTheme.dark()`) — درجات متدرجة مريحة بدون أسود قاسٍ أو رمادي فاقع
- خلفية الشاشة الرئيسية (`scaffoldBackgroundColor`): `#121316`
- خلفية الشريط العلوي وشريط التنقل (`appBarBg` / `navBg`): `#181A20`
- خلفية البطاقات والحوارات واللوحات السفلية (`cardBg`): `#1E2027` مع حدود دقيقة `#323642` (`subtleBorder`)
- حقول الإدخال والأسطح المرتفعة (`inputDecorationTheme.fillColor` / `elevatedSurface`): `#242730` و`#252831`
- النص الأساسي والثانوي (`onSurface` / `onSurfaceVariant`): `#ECEFF4` و`#B4BCCB`
- ألوان `SkeletonTheme.dark`: **`Colors.grey.shade800` (أساسي)** و**`Colors.grey.shade700` (لمعان)**

---

## 2. توحيد الدلالات اللونية (`AppSemanticColors`)

لتجنب تفاوت القراءة بين الفاتح والداكن عند استخدام ألوان ثابتة مثل `Colors.orange.shade700` و`Colors.green.shade700`، تم نقل جميع ألوان التقييمات والشبكة والحدود إلى `AppSemanticColors`:

| الدلالة | الفاتح (`light`) | الداكن (`dark`) | الاستخدام |
|---|---|---|---|
| `ratingAgain` | `#C62828` | `#F87171` | زر Again + شريط توزيع الإحصائيات + شارة Learning |
| `ratingHard` | `#D97706` | `#FBBF24` | زر Hard + شارة Due |
| `ratingGood` | `#1E5AA8` | `#60A5FA` | زر Good + شارة Scheduled |
| `ratingEasy` | `#15803D` | `#4ADE80` | زر Easy + شارة New |
| `chartGrid` | `#E5EAF2` | `#2B2F3A` | خطوط شبكة الرسم البياني في `StatisticsTab` |

---

## 3. تجربة التبديل والحفظ في الإعدادات

- تمت إضافة **مفتاح Dark Mode مباشر (`SwitchListTile`)** في `SettingsTab` فوق مبدل الأوضاع الثلاثي (`System` / `Light` / `Dark`) لتسهيل التبديل بلمسة واحدة مع الحفاظ على خيار متابعة النظام.
- تُحفظ القيمة فورًا في `SharedPreferences` عبر `SettingsRepository` (`pref_theme_mode`) وتُستعاد عند إعادة تشغيل التطبيق (`SettingsController`).
- تغطي جميع العناصر الأساسية (`CardThemeData`, `DialogThemeData`, `BottomSheetThemeData`, `DividerThemeData`, `ChipThemeData`, `InputDecorationTheme`, `SnackBarThemeData`, `NavigationBarThemeData`) كلا الوضعين بشكل متناسق.
