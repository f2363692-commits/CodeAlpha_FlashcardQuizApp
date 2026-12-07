# 05 — تدقيق واجهات المستخدم (UX/UI) والأمان واختبارات Android

## 1. تدقيق الشاشات وتجربة المستخدم (UX/UI)

| الشاشة | التدويل (RTL/LTR) | حالات الفراغ/التحميل/الخطأ | العيوب والملاحظات المكتشفة |
|---|---|---|---|
| **StudyHomeTab** (`study_home_tab.dart`) | متوافق مبدئيًا | يعرض `EmptyCardsView` و`CircularProgressIndicator` و`Retry` | 1) حقل البحث بلا `TextEditingController`، فمسح البحث برمجيًا لا يفرغ النص المرئي (`DEF-009`).<br>2) نقر بطاقة يفتح الدراسة الخطية متجاهلًا التصفية والبحث والترتيب (`DEF-009`).<br>3) البطاقات المجدولة غير المستحقة تعرض شارة `All/الكل` (`DEF-009`).<br>4) عداد زر `Review Due Cards` لا يأخذ `selectedDeck` بالاعتبار. |
| **FlashcardFormScreen** (`flashcard_form_screen.dart`) | متوافق | تحقق من الفراغ بعد `trim()` + `Save`/`Cancel` | 1) الضغط على زر الرجوع في نظام Android لا ينظف `_stagedNewMedia` لعدم استخدام `PopScope` (`DEF-008`).<br>2) لا يوجد تحذير فقدان تعديلات غير محفوظة عند الضغط على رجوع. |
| **StudySessionScreen** (`study_session_screen.dart`) | متوافق عدا الأسهم والفترات | يعرض حالات فارغة وإكمال الجلسة | 1) إعادة إدراج `Again` بحالة قديمة (`DEF-002`).<br>2) وحدات الفترات (`1m`, `4d`) غير مترجمة للعربية، وأيقونات `chevron_left/right` لا تنعكس في RTL (`DEF-010`).<br>3) `dispose` يستدعي `endSession` دون انتظار، ولا يعالج الخروج قبل انتهاء `_loadSession` (`DEF-010`). |
| **DecksTab & DeckDetailScreen** (`decks_tab.dart`) | متوافق | حالة فارغة للمجموعات والبطاقات | `DeckDetailScreen` يستخدم `StreamBuilder` دون معالجة `snapshot.hasError` أو `ConnectionState.waiting`؛ ولا يوجد منتقي ألوان للمجموعة في `_showDeckDialog`. |
| **StatisticsTab** (`statistics_tab.dart`) | متوافق | يعالج `loading`/`error`/`statsNoReviews` | المحور العمودي للرسم البياني يظهر قيمًا عشرية (`0.2`, `0.4`) عندما يكون أقصى عدد مراجعات `0` (`DEF-012`). |
| **SettingsTab** (`settings_tab.dart`) | متوافق | مؤشر انشغال `_busyBackup` ورسائل نجاح/خطأ | 1) `clearAllLocalData` لا يعيد ضبط `SharedPreferences` ولا يحذف مجلد `backups/` ولا يسجل الخروج من Google (`DEF-013`).<br>2) عرض نصوص `sync_outbox` الخاصة بالمزامنة السحابية رغم إزالة Laravel (`DEF-017`). |

### الوصول والتباين (Accessibility)
- الأزرار تعتمد `minimumSize: Size(48, 48)` في `app_theme.dart`.
- أزرار تقييم FSRS (`_RatingButton`) تستخدم أيقونة + نص + فترة، ولا تعتمد على اللون وحده (`NFR-12`).
- يُنصح بإضافة `Semantics` صريح لبطاقة السؤال/الإجابة ولمؤشر شريط التقدم، واختبارها مع `textScaler = 1.5x` على عرض `360dp`.

---

## 2. تدقيق الأمان والخصوصية

| البند | الحالة | التفاصيل والأثر |
|---|---|---|
| **نقل الشبكة (`AndroidManifest.xml`)** | **عيب P1 (`DEF-006`)** | وجود `android:usesCleartextTraffic="true"` يسمح باتصالات HTTP غير مشفرة خلافًا لـ `NFR-06`. |
| **تشفير SQLite المحلية** | **غير مشفرة (خطر موثق)** | تستخدم قاعدة البيانات `flashcard_quiz_app.sqlite` عبر `sqlite3_flutter_libs` دون تشفير SQLCipher. مقبول في نطاق التطبيق الشخصي بالاعتماد على عزل تطبيقات Android (`-rw------- u0_a766`)، لكنه يُوثّق كقرار/خطر أمني إذا خزّن المستخدم بيانات حساسة؛ ولا يُضاف التشفير دون تحليل أثره على الأداء والنسخ الاحتياطي. |
| **التحقق من ملفات الاستيراد** | **حماية المسارات منفذة، SHA-256 ناقص** | منع Path Traversal (`..`, `:`, `/`) منفذ؛ فحص `checksum_sha256` غير مطبّق (`DEF-004`)؛ التحقق من MIME يعتمد على الامتداد فقط (`DEF-007`). |
| **الأسرار ومفاتيح API** | **آمن** | لا توجد مفاتيح API أو كلمات مرور أو أسرار مضمنة في الكود. |
| **التسريب في السجلات (Logs)** | **آمن** | لا توجد عبارات `print` أو `debugPrint` تطبع محتوى البطاقات أو بيانات المستخدم. |
| **حذف بيانات التطبيق** | **ناقص (`DEF-013`)** | `clearAllLocalData` يترك مجلد `backups/` و`SharedPreferences` وجلسة `GoogleSignIn`. |

---

## 3. تدقيق Android الفعلي (الجهاز المربوط)

تم التحقق مباشرة عبر `adb` من الجهاز المتصل:
- **الجهاز:** `R5CWC4KJJ2F` (`model: SM_S928B` — مصرح `device`).
- **إعدادات SDK المثبتة فعليًا (`dumpsys package`):** `versionCode=1`, `minSdk=24`, `targetSdk=36`.
- **تاريخ التثبيت الفعلي:** `2026-12-06 03:51:36`.
- **عملية التطبيق الجارية:** `pidof com.flashcardquiz.flashcard_quiz_app` -> `1867`.
- **تهيئة SQLite على الهاتف (`run-as`):** تم العثور على الملف `app_flutter/flashcard_quiz_app.sqlite` بحجم `114,688` بايت بصلاحيات `-rw-------`.
- **ما لم يُختبر تفاعليًا على شاشة الهاتف في هذا التدقيق:**
  - اختيار صورة عبر `ImagePicker` أو ملف صوتي عبر `FilePicker` وتشغيله عبر `AudioPlayer`.
  - إتمام دورة `Export ZIP -> Share to Drive -> Import` على الجهاز.
  - تسجيل الدخول المباشر عبر `GoogleSignIn` (يتطلب إضافة SHA-1 `1A:C7:52:C5:AA:35:46:5A:B8:7A:C7:2C:A4:14:36:CA:6D:DB:F9:6A` في Google Cloud Console).
