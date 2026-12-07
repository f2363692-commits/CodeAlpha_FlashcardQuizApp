# 07 — سجل العيوب الهندسي (Defect Register)

> تصنيف الشدة: **P0 Critical** | **P1 High** | **P2 Medium** | **P3 Low**

---

## DEF-001 — ازدواج `data.json` داخل أرشيف ZIP وتسريب `_local_path`
- **Severity:** `P0 Critical`
- **Description:** تضيف دالة `BackupService.exportZipFile()` الملف `data.json` مرتين داخل الأرشيف؛ النسخة الأولى تحوي حقل `_local_path` (مسار نظام الملفات الخاص بالجهاز).
- **Evidence:** `mobile/lib/features/backup/data/backup_service.dart` الأسطر `78–103` (`archive.addFile(ArchiveFile('data.json', ...))` في السطر 81 ثم السطر 101).
- **Affected Files:** `mobile/lib/features/backup/data/backup_service.dart`
- **Reproduction Steps:** 1) أرفق صورة ببطاقة. 2) استدعِ `exportZipFile()`. 3) افحص قائمة `ZipDecoder().decodeBytes(...)`.
- **Expected Result:** وجود ملف `data.json` واحد فقط خالٍ من مفاتيح داخلية مثل `_local_path`، وملف `manifest.json` عند اعتماده.
- **Actual Result:** وجود إدخالين باسم `data.json` في الأرشيف، الأول يتضمن `_local_path`.
- **Recommended Fix:** إزالة الإضافة الأولى في السطر 81 وبناء `cleanJsonBytes` وإضافته مرة واحدة فقط بعد تجهيز ملفات الوسائط.
- **Regression Tests:** اختبار وحدة يتحقق من أن عدد إدخالات `data.json` في ZIP يساوي `1`، ولا يحتوي على `_local_path`.

---

## DEF-002 — فساد حالة FSRS عند إعادة إدراج بطاقة `Again` في الجلسة نفسها
- **Severity:** `P1 High`
- **Description:** عند الضغط على `Again` في وضع `fsrsDue`، تعيد الشاشة إدراج كائن `FlashcardItem` القديم في نهاية `_cards` دون تحديث `fsrsState` بالنتيجة الجديدة (`outcome.nextState`).
- **Evidence:** `mobile/lib/features/study/presentation/study_session_screen.dart` الأسطر `102–129` (و`study_repository.dart` يعيد `FsrsReviewOutcome` ولكن لا يُستقبل في السطر 106).
- **Affected Files:** `mobile/lib/features/study/presentation/study_session_screen.dart`
- **Reproduction Steps:** 1) ابدأ جلسة `fsrsDue` ببطاقة واحدة. 2) أظهر الإجابة واضغط `Again`. 3) عند عودة البطاقة في نفس الجلسة، أظهر الإجابة واضغط `Good`.
- **Expected Result:** تستخدم المراجعة الثانية `outcome.nextState` (`state=Learning`, `reps=1`) وتعرض معاينات فترتها الصحيحة.
- **Actual Result:** تُستخدم الحالة القديمة (`New`, `reps=0`) في `previewAll` وفي `recordReview` الثاني، مما يفسد `state_before` و`stability` و`difficulty`.
- **Recommended Fix:** استقبال `final outcome = await ref.read(studyRepositoryProvider).recordReview(...)` وإنشاء نسخة محدثة من `FlashcardItem` تحمل `fsrsState: outcome.nextState` قبل إضافتها لنهاية `_cards`.
- **Regression Tests:** اختبار تكامل/واجهة ينفذ `Again` ثم `Good` على نفس البطاقة في جلسة واحدة ويتحقق من `review_logs` و`fsrs_states`.

---

## DEF-003 — فجوة مراجعة اليوم نفسه في حالة `Review` وغياب مقارنة مكتبة مرجعية لـ FSRS-5
- **Severity:** `P1 High`
- **Description:** 1) `Fsrs5Engine.review` في فرع `Review` لا يطبق معادلة `shortTermStability` (`w[17], w[18]`) عند `elapsedDays < 1.0`؛ 2) لا يضمن ترتيب الفترات `Hard <= Good <= Easy`؛ 3) لا يتحقق من `weights.length >= 19`؛ 4) لم تُجرَ مقارنة متقاطعة مع مكتبة `fsrs` الرسمية لتعذر تحميلها من `pub.dev`.
- **Evidence:** `mobile/lib/features/spaced_repetition/domain/fsrs5_engine.dart` الأسطر `180–220` و`302–310`؛ ونتيجة `fsrs_verify.dart` (`S=15.69105` مقابل `22.08941`).
- **Affected Files:** `mobile/lib/features/spaced_repetition/domain/fsrs5_engine.dart`, `mobile/lib/features/spaced_repetition/domain/fsrs_models.dart`
- **Reproduction Steps:** راجع بطاقة جديدة بـ `Easy` (تصبح `Review`) ثم راجعها فورًا في نفس اليوم (`elapsedDays = 0`) بـ `Good`.
- **Expected Result:** تحديث الاستقرار عبر معادلة المدى القصير لـ FSRS-5 (`~22.08941`) والتحقق من مطابقة Golden Vectors الرسمية.
- **Actual Result:** `_recallStability` بـ `R=1.0` يرجع `15.69105` دون تغيير الاستقرار.
- **Recommended Fix:** إضافة معالجة `if (elapsedDays < 1.0)` داخل فرع `Review` باستخدام `_shortTermStability`، وضمان رتابة الفترات بين `Hard/Good/Easy`، والتحقق من `w.length >= 19`، وتثبيت حزمة `fsrs` الرسمية عند توفر الاتصال للتحقق المرجعي.
- **Regression Tests:** اختبارات مرجعية لمراجعة اليوم نفسه في `Review` واختبارات Golden Vectors كاملة.

---

## DEF-004 — ثغرات سلامة البيانات والملفات اليتيمة عند استيراد النسخ الاحتياطية
- **Severity:** `P1 High`
- **Description:** 1) عدم مقارنة `checksum_sha256` عند استيراد وسائط ZIP؛ 2) نسخ ملفات الوسائط للقرص قبل فحص `DuplicateImportStrategy.skip` مما يخلّف ملفات يتيمة؛ 3) `overwrite` يضيف صفوف `card_media` جديدة دون إزالة القديمة؛ 4) `skip` على مجموعة محذوفة (`deletedAt != null`) يربط البطاقات المستوردة بمجموعة محذوفة.
- **Evidence:** `mobile/lib/features/backup/data/backup_service.dart` الأسطر `361–379`, `392–406`, `433–435`, `487–502`.
- **Affected Files:** `mobile/lib/features/backup/data/backup_service.dart`
- **Reproduction Steps:** 1) استورد ZIP مع إستراتيجية `skip` لبطاقة موجودة ولها صورة. 2) افحص مجلد `media/images/`. 3) أو عدّل بايتًا في الصورة داخل ZIP واستورده.
- **Expected Result:** رفض الملف المعدل عند عدم تطابق SHA-256؛ عدم كتابة أي ملف لبطاقة متخطاة؛ استبدال وسائط البطاقة عند `overwrite`؛ وعدم ربط بطاقات بمجموعة محذوفة.
- **Actual Result:** يُقبل الملف المعدل بصمت، وتبقى ملفات يتيمة عند `skip`، وتتضاعف وسائط `overwrite`.
- **Recommended Fix:** التحقق من `checksum_sha256` قبل قبول المرفق، تأجيل نسخ/حذف ملفات الوسائط للبطاقات المقبولة فقط، حذف/استبدال `card_media` القديمة عند `overwrite`، ومعالجة المجموعات ذات `deletedAt != null` بإعادة إحيائها أو فك ارتباطها عند `skip`.
- **Regression Tests:** اختبارات استيراد لـ `skip` و`overwrite` والتحقق من عدم بقاء ملفات يتيمة وفشل الاستيراد عند تغيير SHA-256.

---

## DEF-005 — عدم تفاعل `watchFlashcards` و`watchDecks` مع التغييرات العابرة للجداول والزمن
- **Severity:** `P1 High`
- **Description:** `FlashcardRepository.watchFlashcards` يشترك فقط في `flashcards`، لذا لا يتحدث العرض عند تعديل اسم مجموعة أو مراجعة بطاقة في `fsrs_states` أو تعديل `card_media`. كما أن `DeckRepository.watchDecks` يلتقط `DateTime.now()` مرة واحدة عند الاشتراك.
- **Evidence:** `mobile/lib/features/flashcards/data/flashcard_repository.dart` الأسطر `29–31`؛ و`mobile/lib/features/decks/data/deck_repository.dart` السطر `40`.
- **Affected Files:** `mobile/lib/features/flashcards/data/flashcard_repository.dart`, `mobile/lib/features/decks/data/deck_repository.dart`
- **Reproduction Steps:** 1) افتح `StudyHomeTab` واضغط فلتر `Due`. 2) ادخل جلسة `fsrsDue` وراجع بطاقة بـ `Easy`. 3) ارجع إلى `StudyHomeTab`.
- **Expected Result:** تختفي البطاقة من قائمة `Due` ويتحدث عدادها فورًا.
- **Actual Result:** تبقى القائمة قديمة لأن `fsrs_states` تغيرت دون تغير صف `flashcards`.
- **Recommended Fix:** استخدام `customSelect(..., readsFrom: {_db.flashcards, _db.decks, _db.fsrsStates, _db.cardMediaItems}).watch()` كمحفّز للتدفق التفاعلي، وتمرير التوقيت الحالي ديناميكيًا عند حساب `due_count`.
- **Regression Tests:** اختبار تكامل يتحقق من تحديث stream `watchFlashcards(filter: due)` فور استدعاء `studyRepo.recordReview(...)` و`deckRepo.updateDeck(...)`.

---

## DEF-006 — السماح باتصالات HTTP غير مشفرة في `AndroidManifest.xml`
- **Severity:** `P1 High`
- **Description:** الخاصية `android:usesCleartextTraffic="true"` مفعّلة في `AndroidManifest.xml` (بقايا مرحلة اختبار خادم HTTP محلي)، مما يخالف `NFR-06` (HTTPS فقط).
- **Evidence:** `mobile/android/app/src/main/AndroidManifest.xml` السطر `6`.
- **Affected Files:** `mobile/android/app/src/main/AndroidManifest.xml`
- **Reproduction Steps:** فحص `AndroidManifest.xml` السطر 6.
- **Expected Result:** عدم تفعيل `usesCleartextTraffic` (أو عدم وجوده ليصبح الافتراضي `false` على Android 9+).
- **Actual Result:** `android:usesCleartextTraffic="true"` موجودة.
- **Recommended Fix:** إزالة السطر `android:usesCleartextTraffic="true"` من `AndroidManifest.xml`.
- **Regression Tests:** فحص تلقائي أو مراجعة manifest بعد البناء.

---

## DEF-007 — التحقق من MIME يعتمد على امتداد الملف فقط
- **Severity:** `P2 Medium`
- **Description:** يتحقق `MediaStorageService` من الامتداد (`p.extension(...)`) دون فحص التوقيع الثنائي (Magic Bytes) لمحتوى الصورة أو الصوت.
- **Evidence:** `mobile/lib/features/media/data/media_storage_service.dart` الأسطر `69–78` و`117–124`.
- **Affected Files:** `mobile/lib/features/media/data/media_storage_service.dart`
- **Reproduction Steps:** أعد تسمية ملف نصي أو تنفيذي إلى `fake.png` وحاول استيراده عبر `importFile`.
- **Expected Result:** رفض الملف لأن محتواه ليس صورة PNG صالحة.
- **Actual Result:** يُقبل الملف ويُخزن على أنه `image/png`.
- **Recommended Fix:** إضافة فحص ترويسة البايتات الأولية (Magic Bytes لـ PNG/JPEG/WEBP وMP3/WAV/OGG/M4A) قبل حفظ الملف.
- **Regression Tests:** اختبار وحدة يمرر ملفًا مزيفًا بامتداد `.png` ومحتوى نصي ويتوقع `MediaValidationException`.

---

## DEF-008 — تسريب ملفات وسائط يتيمة عند حذف البطاقة أو الرجوع بزر النظام
- **Severity:** `P2 Medium`
- **Description:** 1) `deleteFlashcard` لا يمسح `card_media` أو الملفات المحلية المرتبطة؛ 2) `FlashcardFormScreen` لا يستخدم `PopScope` لتنظيف `_stagedNewMedia` عند الرجوع بزر الجهاز.
- **Evidence:** `mobile/lib/features/flashcards/data/flashcard_repository.dart` الأسطر `270–298`؛ `mobile/lib/features/flashcards/presentation/flashcard_form_screen.dart` الأسطر `141–162`.
- **Affected Files:** `flashcard_repository.dart`, `flashcard_form_screen.dart`
- **Reproduction Steps:** أنشئ بطاقة مع صورة ثم احذف البطاقة (أو أرفق صورة واضغط زر الرجوع في Android).
- **Expected Result:** حذف ملفات الوسائط المرتبطة أو تنظيف الملفات المؤقتة عند الإلغاء بأي وسيلة.
- **Actual Result:** تبقى الملفات على القرص داخل `media/images/` بلا مرجع نشط.
- **Recommended Fix:** تغليف `FlashcardFormScreen` بـ `PopScope` لتنظيف `_stagedNewMedia` عند الإلغاء، وتحديث `deleteFlashcard` لتحديد `card_media.deletedAt` وحذف الملفات المحلية المرتبطة.
- **Regression Tests:** اختبار مستودع يتحقق من اختفاء الملف المحلي بعد `deleteFlashcard`، واختبار واجهة لرجوع `Navigator.maybePop()`.

---

## DEF-009 — عدم تزامن حقل البحث وفقدان نطاق التصفية عند الدراسة وتسمية `All` المضللة
- **Severity:** `P2 Medium`
- **Description:** 1) `TextField` للبحث لا يرتبط بـ `TextEditingController`، فلا يُفرغ بصريًا عند مسح الفلاتر؛ 2) النقر على بطاقة يفتح جلسة لكل بطاقات المجموعة دون احترام البحث/الفلتر/الترتيب؛ 3) البطاقات المراجعة غير المستحقة تعرض شارة `All/الكل`؛ 4) عداد `dueCount` على الزر لا يتغير بتغيير فلتر المجموعة.
- **Evidence:** `mobile/lib/features/flashcards/presentation/study_home_tab.dart` الأسطر `26`, `124–138`, `178–184`, `204–213`, `397–402`.
- **Affected Files:** `mobile/lib/features/flashcards/presentation/study_home_tab.dart`
- **Reproduction Steps:** اكتب كلمة بحث في `StudyHomeTab` ثم اضغط أيقونة المسح `X`.
- **Expected Result:** إفراغ حقل البحث، وحصر الجلسة على البطاقات المفلترة عند فتح بطاقة منها، وعرض تسمية حالة واضحة.
- **Actual Result:** يبقى النص مكتوبًا في `TextField` رغم تصفير `searchQueryProvider`.
- **Recommended Fix:** تحويل `StudyHomeTab` إلى `ConsumerStatefulWidget` مع `TextEditingController` متزامن، وتمرير قائمة البطاقات الحالية أو معايير التصفية، واستخدام تسمية مخصصة مثل `Scheduled / مجدولة`.
- **Regression Tests:** اختبار واجهة يكتب نص بحث ويضغط زر `X` ويتحقق من فراغ حقل الإدخال.

---

## DEF-010 — مشاكل دورة حياة `StudySessionScreen` والتوطين والاتجاه في RTL
- **Severity:** `P2 Medium`
- **Description:** 1) `dispose` يستدعي `endSession` كـ Future غير منتظر ولا يعالج الخروج قبل انتهاء `_loadSession`؛ 2) حذف آخر بطاقة بعد مراجعات سابقة في FSRS يعرض شاشة فارغة بدل إكمال الجلسة؛ 3) `_formatInterval` يعرض `'m'/'h'/'d'` بالإنجليزية داخل العربية، وأيقونات `chevron_left/right` لا تنعكس في RTL.
- **Evidence:** `mobile/lib/features/study/presentation/study_session_screen.dart` الأسطر `56–62`, `64–91`, `178–184`, `187–194`, `511–521`.
- **Affected Files:** `mobile/lib/features/study/presentation/study_session_screen.dart`, `app_ar.arb`, `app_en.arb`
- **Reproduction Steps:** بدّل اللغة إلى العربية وافتح جلسة دراسة خطية أو FSRS.
- **Expected Result:** انعكاس أسهم السابق/التالي منطقيًا مع RTL، وتوطين وحدات الزمن (`د`، `س`، `ي`)، وإغلاق الجلسة بأمان حتى مع الخروج المبكر.
- **Actual Result:** وحدات زمن إنجليزية، وأسهم غير متكيفة مع RTL، واحتمال ترك جلسة مفتوحة عند الإغلاق السريع.
- **Recommended Fix:** توطين وحدات الفترات في ARB، واستخدام `Icons.arrow_back`/`arrow_forward` أو `Directionality` لأزرار السابق/التالي، ومعالجة `_disposed` في `_loadSession`.
- **Regression Tests:** اختبار واجهة لحذف آخر بطاقة بعد مراجعة، والتحقق من النصوص العربية في RTL.

---

## DEF-011 — غياب `onUpgrade` في Drift، وجدول `user_preferences` غير المستخدم، ونمو `sync_outbox`
- **Severity:** `P2 Medium`
- **Description:** `AppDatabase` لا يحتوي على `onUpgrade` رغم إضافة `Decks.conflictPayload`، وجدول `user_preferences` غير مستخدم نهائيًا، و`sync_outbox` يتراكم فيه سجل لكل عملية محلية بلا أي مستهلك أو تنظيف.
- **Evidence:** `mobile/lib/core/database/app_database.dart` الأسطر `23–34`؛ `mobile/lib/core/database/tables.dart` الأسطر `129–153`؛ `mobile/lib/core/database/outbox_helper.dart`.
- **Affected Files:** `app_database.dart`, `tables.dart`, `outbox_helper.dart`, `settings_repository.dart`
- **Reproduction Steps:** أنشئ وعدّل 1,000 بطاقة محليًا؛ افحص عدد الصفوف في `sync_outbox` و`user_preferences`.
- **Expected Result:** إستراتيجية ترحيل واضحة (`schemaVersion` + `onUpgrade`)، وقرار واضح بربط أو إزالة `user_preferences`، ومنع تضخم `sync_outbox` بلا داعٍ في الوضع المحلي الصرف.
- **Actual Result:** `user_preferences` فارغ دائمًا، و`sync_outbox` ينمو مع كل كتابة دون تفريغ.
- **Recommended Fix:** ترقية `schemaVersion` مع `onUpgrade` آمن، وتحديد سياسة صريحة لعدم الكتابة في `sync_outbox` إلا عند تفعيل مزامنة مستقبلية (أو وضع حد/تنظيف)، ومواءمة `user_preferences`.
- **Regression Tests:** اختبار migration من `schemaVersion = 1` إلى `2` على قاعدة بيانات اختبارية.

---

## DEF-012 — تدريج محور الرسم البياني العشري وإكمال مشغل الصوت
- **Severity:** `P2 Medium`
- **Description:** 1) `_ActivityBarChart` يعرض أرقامًا عشرية (`0.2`, `0.4`) على المحور العمودي عند عدم وجود مراجعات؛ 2) `CardAudioPlayer` لا يراقب `onPlayerComplete` أو أخطاء البث؛ 3) `CardImagePreview` يستدعي `existsSync()` في `build()`.
- **Evidence:** `mobile/lib/features/statistics/presentation/statistics_tab.dart` الأسطر `206–220`؛ `mobile/lib/features/media/presentation/card_media_widgets.dart` الأسطر `25`, `117–133`.
- **Affected Files:** `statistics_tab.dart`, `card_media_widgets.dart`
- **Reproduction Steps:** افتح تبويب الإحصائيات قبل إجراء أي مراجعات؛ أو شغّل ملفًا صوتيًا حتى نهايته.
- **Expected Result:** أرقام صحيحة فقط على المحور العمودي، وعودة أيقونة الصوت إلى Play عند انتهاء التشغيل.
- **Actual Result:** قيم عشرية على المحور العمودي، ولا يتغير زر الإيقاف تلقائيًا عند انتهاء المقطع إذا لم يُحدَّث `onPlayerStateChanged`.
- **Recommended Fix:** ضبط `interval: 1` (أو ديناميكي صحيح) في `SideTitles` لمحور Y، وإضافة مستمع `onPlayerComplete` و`onLog` في `CardAudioPlayer`.
- **Regression Tests:** اختبار واجهة لـ `StatisticsTab` بحالة `0` مراجعات.

---

## DEF-013 — قصور `clearAllLocalData` وجاهزية Google Sign-In الحية
- **Severity:** `P2 Medium`
- **Description:** 1) `clearAllLocalData()` يترك مجلد `backups/` وإعدادات `SharedPreferences` وجلسة Google دون مسح؛ 2) تسجيل الدخول المباشر عبر `GoogleSignIn` يعتمد على تسجيل SHA-1 في Google Cloud Console ولم يُختبر حيًا على الهاتف بعد.
- **Evidence:** `mobile/lib/features/sync/data/sync_diagnostics_repository.dart` الأسطر `58–71`؛ `google_drive_backup_service.dart` الأسطر `76–88`.
- **Affected Files:** `sync_diagnostics_repository.dart`, `settings_tab.dart`, `google_drive_backup_service.dart`
- **Reproduction Steps:** صدّر نسخة احتياطية ثم نفّذ `Reset All Local Data`؛ افحص مجلد `backups/` في `ApplicationDocumentsDirectory`.
- **Expected Result:** إزالة جميع الملفات المحلية بما فيها `backups/` أو إبلاغ المستخدم، وتوثيق/اختبار OAuth Client ID على جهاز فعلي.
- **Actual Result:** تبقى ملفات `backups/` وإعدادات التطبيق.
- **Recommended Fix:** إضافة حذف مجلد `backups/` (اختياريًا أو كليًا مع تنبيه واضح) وتسجيل الخروج من `GoogleSignIn` عند مسح البيانات، واختبار Google Drive حيًا بعد تسجيل SHA-1.
- **Regression Tests:** اختبار وحدة يتحقق من حذف مجلدات `media/` و`backups/` في `clearAllLocalData()`.

---

## DEF-014 — عدم اتساق الوثائق الهندسية مع التنفيذ الفعلي بعد إزالة Laravel
- **Severity:** `P2 Medium`
- **Description:** الوثائق في `docs/01` و`docs/02` ما زالت تتضمن تفاصيل Laravel وPostgreSQL وعقود API ووجود `manifest.json` في ZIP، ولم تُضف `conflict_payload` إلى جدول `DECKS` في ERD.
- **Evidence:** `docs/01_DECISION_LOG_AND_REQUIREMENTS_TRACEABILITY.md` الأسطر `15–25`؛ `docs/02_ERD_AND_DATA_MODEL.md` الأسطر `14–25`, `189–204`.
- **Affected Files:** `docs/01_DECISION_LOG_AND_REQUIREMENTS_TRACEABILITY.md`, `docs/02_ERD_AND_DATA_MODEL.md`
- **Recommended Fix:** تحديث الوثائق لتعكس النطاق المعتمد النهائي (Flutter-Only + Google Drive Backup) ومطابقة بنية ZIP.

---

## DEF-015 — تسمية تطبيق Android الخام وتوقيع Release بمفتاح Debug
- **Severity:** `P3 Low`
- **Description:** `android:label="flashcard_quiz_app"` يظهر باسم برمجي؛ وإعداد `release` يستخدم `signingConfigs.getByName("debug")`.
- **Evidence:** `mobile/android/app/src/main/AndroidManifest.xml` السطر `4`؛ `mobile/android/app/build.gradle.kts` السطر `37`.
- **Affected Files:** `AndroidManifest.xml`, `build.gradle.kts`
- **Recommended Fix:** تغيير `android:label` إلى `"Flashcard Quiz"` (أو توطينه عبر `strings.xml`)، وإعداد مفتاح توقيع Release حقيقي قبل النشر.

---

## DEF-016 — تجاوز التحقق الصارم لـ JVM Target في Gradle
- **Severity:** `P3 Low`
- **Description:** إضافة `kotlin.jvm.target.validation.mode=ignore` في `gradle.properties` لتخطي تعارض `:image_picker_android:compileDebugKotlin`.
- **Evidence:** `mobile/android/gradle.properties` السطر `3`.
- **Affected Files:** `mobile/android/gradle.properties`, `mobile/android/build.gradle.kts`
- **Recommended Fix:** ضبط توافق Kotlin/Java أو ترقية/تقييد إصدار `image_picker_android` بما يزيل الحاجة لوضع `ignore` عند توفر التحديثات.

---

## DEF-017 — كود ميت (`AuthException`) ونصوص مزامنة سحابية قديمة في الإعدادات
- **Severity:** `P3 Low`
- **Description:** بقاء `AuthException` في `app_exceptions.dart` بلا أي مستخدم، وبقاء بطاقة `Offline-First Sync Status` في `settings_tab.dart` تعرض عدد عمليات `Outbox` كأنها تنتظر مزامنة خادمية.
- **Evidence:** `mobile/lib/core/errors/app_exceptions.dart` السطر `30`؛ `mobile/lib/features/settings/presentation/settings_tab.dart` الأسطر `370–397`.
- **Affected Files:** `app_exceptions.dart`, `settings_tab.dart`
- **Recommended Fix:** إزالة `AuthException` غير المستخدم واستبدال البطاقة بمؤشر حالة قاعدة البيانات المحلية/النسخ الاحتياطي.

---

## DEF-018 — فجوات تغطية الاختبارات الآلية والتفاعلية على الجهاز
- **Severity:** `P3 Low`
- **Description:** لا توجد اختبارات آلية تغطي `DecksTab`, `StatisticsTab`, `SettingsTab`, حذف البطاقة النشطة من `StudySessionScreen`, قياس أداء 5,000 بطاقة (`NFR-02`), أو اختبارات تكامل تفاعلية للميديا وGoogle Drive على Android.
- **Evidence:** محتويات `mobile/test/` (4 ملفات / 15 اختبارًا فقط).
- **Affected Files:** `mobile/test/`
- **Recommended Fix:** توسيع مجموعة الاختبارات وفق خطة الإصلاح في `08_CORRECTION_ROADMAP.md`.
