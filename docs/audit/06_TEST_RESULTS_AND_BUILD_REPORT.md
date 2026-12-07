# 06 — تقرير نتائج الاختبارات والبناء الفعلي

**تاريخ التنفيذ:** 2026-12-06  
**البيئة:** Windows 11، Flutter `3.41.7`، Dart `3.11.5`، Android SDK `36.1.0`، OpenJDK `21.0.8`، مع `NO_PROXY=127.0.0.1,localhost` ووضع `--offline` لـ pub بسبب خطأ TLS/Proxy في البيئة مع `pub.dev`.

---

## 1. سلسلة أوامر التحقق المنفذة

| # | الأمر | الحالة | الملاحظات الفعلية |
|---|---|---|---|
| 1 | `flutter pub get --offline` | **نجح (Exit 0)** | حُلّت جميع الاعتماديات من `E:\.pub-cache`. |
| 2 | `dart run build_runner build --delete-conflicting-outputs` | **نجح (Exit 0)** | استغرق 37 ثانية، وكتب 71 مخرجًا بما فيها `app_database.g.dart`. |
| 3 | `flutter gen-l10n` | **نجح (Exit 0)** | ولّد ملفات التوطين العربية والإنجليزية. |
| 4 | `flutter analyze` | **نجح (Exit 0)** | `No issues found! (ran in 6.0s)`. |
| 5 | `flutter test --reporter expanded` | **نجح (15/15، Exit 0)** | جميع الاختبارات الحالية نجحت؛ انظر التفاصيل والفجوات أدناه. |
| 6 | `flutter build apk --debug` | **نجح (Exit 0)** | بُني `mobile/build/app/outputs/flutter-apk/app-debug.apk` خلال 76.0s (بشرط `kotlin.jvm.target.validation.mode=ignore` في `gradle.properties`). |
| 7 | `adb -s R5CWC4KJJ2F install -r ...` + `am start` | **نجح (Exit 0)** | `Performing Streamed Install` -> `Success` -> `PID 1867`، والملف `flashcard_quiz_app.sqlite` تهيأ بحجم `114,688` بايت. |

---

## 2. جرد الاختبارات الحالية (15 اختبارًا: 15 ناجح، 0 فاشل، 0 متخطى)

1. `test/unit/fsrs5_engine_test.dart` (**4 اختبارات ناجحة**):
   - تثبيت `algorithmVersion` و`parametersVersion`.
   - انتقالات البطاقة الجديدة (`Again / Hard / Good / Easy`).
   - تقييد الصعوبة `[1.0, 10.0]` وزيادة `lapses`.
   - تقييد `maximumIntervalDays` وتناقص `retrievability`.
2. `test/unit/google_drive_backup_service_test.dart` (**2 اختباران ناجحان — باستخدام Mock**):
   - `signIn` ومعالجة `ApiException: 10`.
   - رفض `uploadBackup` دون تسجيل دخول.
3. `test/unit/repositories_and_backup_test.dart` (**6 اختبارات ناجحة — SQLite In-Memory**):
   - رفض النص الفارغ بعد `trim()` (`BR-01`).
   - نقل البطاقات إلى `Uncategorized` عند حذف المجموعة (`BR-05`).
   - البحث العربي والإنجليزي + تسجيل `sync_outbox`.
   - تسجيل المراجعة وتحديث `fsrs_states` و`review_logs` والإحصائيات.
   - رفض الامتداد المخالف وقبول الصورة في `MediaStorageService`.
   - تصدير/استيراد ZIP + رفض `Path Traversal`.
4. `test/widget/app_widget_test.dart` (**3 اختبارات ناجحة**):
   - تدفق دراسة CodeAlpha (`Show Answer`, حدود `Previous/Next`, إخفاء الإجابة عند التنقل).
   - التبديل للعربية `RTL` والحفاظ على نص البطاقة (`BR-13`).
   - التحقق من نموذج إضافة البطاقة الفارغ (`BR-01`).

---

## 3. فجوات الاختبارات المكتشفة (أسباب عدم كفاية التغطية الحالية)

1. غياب اختبارات التكامل على الجلسة الحقيقية لـ FSRS عند إعادة إدراج `Again` ثم تقييمها بـ `Good` في نفس الجلسة (لم تكشف `DEF-002`).
2. غياب اختبار مرجعي لمراجعة اليوم نفسه في حالة `Review` (`DEF-003`).
3. غياب اختبارات `BackupService` لمسارات: `DuplicateImportStrategy.skip` مع وجود وسائط، `DuplicateImportStrategy.overwrite` مع وجود وسائط قديمة، فحص تكرار `data.json` داخل ZIP، والتحقق من فشل `checksum_sha256` غير المطابق (`DEF-001`, `DEF-004`).
4. غياب اختبارات `watchFlashcards` التفاعلية عند تعديل اسم المجموعة أو إتمام مراجعة FSRS (`DEF-005`).
5. غياب اختبارات واجهة لشاشات `DecksTab`، `StatisticsTab`، `SettingsTab`، وحذف البطاقة النشطة أثناء الجلسة (`FR-CARD-10`).
6. غياب اختبارات الأداء المرجعية (5,000 بطاقة كما حددها `01_DECISION_LOG` البند 13).
