# تقرير تنفيذ المرحلة 1 — إغلاق العيب الحرج P0 (`DEF-001`)

**التاريخ:** 2026-12-06  
**الحالة:** **ناجح ومعتمد للانتقال إلى المرحلة 2 (P1)**

---

## 1. العيوب التي أُصلحت
- **`DEF-001` (P0 Critical):** ازدواج ملف `data.json` داخل أرشيف النسخ الاحتياطي ZIP مع تسريب مسارات الجهاز المحلية `_local_path` في الإدخال الأول.

## 2. الملفات التي تغيرت
1. `mobile/lib/features/backup/data/backup_service.dart`
   - إزالة إضافة `data.json` المبكرة قبل تنظيف `_local_path` من مصفوفة `card_media`.
   - كتابة `data.json` مرة واحدة فقط بعد تنظيف جميع الحقول الداخلية وإضافة ملفات الوسائط.
   - إضافة `manifest.json` الموثّق في `01_DECISION_LOG_AND_REQUIREMENTS_TRACEABILITY.md` (بعدد السجلات وإصدار المخطط)، وتجاهله بأمان عند الاستيراد.
2. `mobile/test/unit/repositories_and_backup_test.dart`
   - إضافة اختبار انحدار مخصص يتحقق من وجود `data.json` واحد فقط في ZIP، وخلوه من `_local_path`، ووجود `manifest.json` بأعداد مطابقة.

## 3. سبب المشكلة والحل
- **السبب الجذري:** كانت دالة `exportZipFile()` تستدعي `archive.addFile(ArchiveFile('data.json', ...))` قبل حلقة الوسائط التي تحذف `_local_path`، ثم تستدعي `archive.addFile` مجددًا بنفس الاسم `data.json`؛ ومكتبة `archive` تضيف الإدخالين معًا في القائمة بدل استبدال الأول.
- **الحل:** معالجة قائمة الوسائط وحذف `_local_path` أولًا، ثم تشفير وإضافة `data.json` مرة واحدة فقط، مع `manifest.json`.

## 4. الاختبارات التي نُفذت ونتائجها
- `flutter analyze` -> `No issues found! (ran in 4.7s)`
- `flutter test --reporter expanded` -> **15 / 15 ناجح** (بما فيها اختبارات `Backup export/import ZIP` وفحص `DEF-001`).

## 5. العيوب المتبقية
- **P0:** `0`
- **P1:** `5` (`DEF-002`, `DEF-003`, `DEF-004`, `DEF-005`, `DEF-006`)
- **P2:** `8` (`DEF-007` .. `DEF-014`)
- **P3:** `4` (`DEF-015` .. `DEF-018`)

## 6. قرار الجاهزية للمرحلة التالية
**جاهز للانتقال إلى المرحلة 2 (إصلاح عيوب P1: `DEF-002` إلى `DEF-006`).**
