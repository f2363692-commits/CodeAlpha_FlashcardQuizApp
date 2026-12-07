# 04 — تدقيق النسخ الاحتياطي والوسائط وسلامة البيانات

## 1. تدقيق النسخ الاحتياطي والاستعادة (`backup_service.dart` و`google_drive_backup_service.dart`)

### النتائج المؤكدة
1. **خلل P0 في `exportZipFile()` (`backup_service.dart` أسطر 78–103 — `DEF-001`):**
   - يُضاف ملف `data.json` إلى `Archive` مرتين: الأولى في السطر 81 وبداخله حقل داخلي `_local_path` يحتوي على المسار المحلي على جهاز المستخدم، والثانية في السطر 101 بعد حذف `_local_path`.
   - دالة `Archive.addFile` في مكتبة `archive` تضيف الإدخال إلى القائمة ولا تستبدل الملف السابق، مما ينتج أرشيف ZIP يحتوي على ملفين بنفس الاسم `data.json`.
2. **خلل P1 غياب التحقق من `checksum_sha256` عند الاستيراد (`backup_service.dart` أسطر 361–379 — `DEF-004`):**
   - رغم حساب `checksum_sha256` وتصديره في `card_media`، وحسابه مجددًا داخل `MediaStorageService.importFromBytes`، لا تتم مقارنة البصمتين عند استيراد ZIP، مما يسمح بقبول ملفات وسائط تالفة أو معدّلة.
3. **خلل P1 تسريب وسائط يتيمة وتكرار مرفقات عند `skip` / `overwrite` (`DEF-004`):**
   - تُنسخ ملفات الوسائط إلى القرص (الأسطر 361–379) **قبل** فحص إستراتيجية التكرار `skip` (الأسطر 433–435). وإذا تم تخطي البطاقة، لا تُحذف الملفات المنسوخة، لأن التنظيف (الأسطر 558–562) يحدث فقط داخل `catch`.
   - عند اختيار `overwrite` لبطاقة موجودة لديها وسائط، يتم إدراج صفوف `card_media` جديدة دون إزالة أو استبدال الصفوف القديمة (الأسطر 487–502).
4. **خلل P1 تخطي مجموعة محذوفة منطقيًا (`DEF-004`):**
   - في الأسطر 392–406، إذا كانت المجموعة موجودة محليًا بحالة `deletedAt != null` واختار المستخدم `skip`، يتم ربط البطاقات المستوردة بمعرّف مجموعة محذوفة، فتختفي البطاقات من واجهة المجموعات.
5. **خلل P2 عدم تطابق الوثائق (`manifest.json`) وتجاهل وسائط JSON (`DEF-014`):**
   - وثيقة `01_DECISION_LOG` تنص على وجود `manifest.json` داخل `.zip`، وهو غير منفذ في `BackupService`.
   - تصدير JSON فقط يتضمن metadata للوسائط، وعند استيراده تُتجاهل الوسائط بصمت (`if (archivePath == null) continue`).
6. **نقاط القوة المثبتة:**
   - حماية `Path Traversal` (`_validateArchiveEntryPath` أسطر 289–296) ترفض `..`, `:`, `/`، ومختبرة في `repositories_and_backup_test.dart`.
   - التحقق من `schema_version` وبنية JSON ورفض الأسئلة/الإجابات الفارغة قبل لمس قاعدة البيانات.
   - التنفيذ الذري للاستيراد داخل `_db.transaction(...)` مع تنظيف الملفات عند رمي استثناء.
7. **تدقيق `GoogleDriveBackupService`:**
   - يستخدم `GoogleSignIn` مع `DriveApi.driveAppdataScope` و`googleapis` دون Firebase.
   - يعالج خطأ `ApiException: 10` (غياب OAuth Client ID في Google Cloud Console) برسالة واضحة (`GoogleBackupException`).
   - محددات: لم يُختبر عمليًا ضد حساب Google حيّ لعدم تسجيل SHA-1 في Google Cloud Console بعد (`DEF-013`).

---

## 2. تدقيق الوسائط: الصور والصوت (`media_storage_service.dart` و`card_media_widgets.dart`)

| البند | الحالة | الدليل والتفاصيل |
|---|---|---|
| **حدود الحجم الفعلية** | **منفذة فعليًا** | `maxImageBytes = 5 * 1024 * 1024` (5MB)، `maxAudioBytes = 15 * 1024 * 1024` (15MB) تُطبق في `importFile` و`importFromBytes` (أسطر 80–87، 126–130). |
| **التحقق من النوع / MIME** | **جزئي (`DEF-007`)** | يفحص امتداد الملف فقط (`.jpg/.jpeg/.png/.webp`, `.mp3/.m4a/.wav/.ogg`) ولا يفحص Magic Bytes لمحتوى الملف. |
| **SHA-256 وأسماء فريدة** | **منفذ** | يستخدم `uuid.v4()` كاسم ملف مع `sha256.convert(bytes)` داخل `ApplicationDocumentsDirectory/media/{images,audio}`. |
| **حماية Path Traversal** | **منفذ** | يستخدم `p.basename(originalName)` وأسماء UUID على القرص، وحماية مسارات الأرشيف في `BackupService`. |
| **الملفات اليتيمة عند الحذف/الرجوع** | **عيوب مؤكدة (`DEF-008`)** | 1) `FlashcardRepository.deleteFlashcard` لا يحذف ملفات الوسائط أو صفوف `card_media`.<br>2) زر الرجوع في نظام Android داخل `FlashcardFormScreen` لا يستدعي تنظيف `_stagedNewMedia` لغياب `PopScope`. |
| **التعامل مع الملفات المفقودة** | **منفذ مع ملاحظة أداء** | `CardImagePreview` و`CardAudioPlayer` يعرضان رسالة `mediaMissing` دون crash؛ لكن `CardImagePreview` يستدعي `existsSync()` داخل `build()` (`DEF-012`). |
| **مشغل الصوت (`CardAudioPlayer`)** | **ناقص جزئيًا (`DEF-012`)** | لا يراقب حدث `onPlayerComplete` لإعادة زر الإيقاف إلى تشغيل تلقائيًا عند انتهاء المقطع، ولا يراقب أخطاء البث من `AudioPlayer`. |
