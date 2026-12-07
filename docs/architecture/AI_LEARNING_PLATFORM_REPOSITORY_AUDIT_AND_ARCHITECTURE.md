# AI Learning Platform – Repository Audit & Technical Architecture Assessment

- **تاريخ التقرير:** `2026-12-06`
- **نطاق الفحص:** المستودع الفعلي للتطبيق في [`E:\Flashcard Quiz App\mobile`](file:///E:/Flashcard%20Quiz%20App/mobile)
- **الوثائق المرجعية المعتمدة كاملةً:**
  1. وثيقة المتطلبات الوظيفية: **AI-Powered Learning Platform (`AI Flashcard Generator, Study Assistant, Interactive Quiz & AI Chat`)** (البنود `1` إلى `17`).
  2. وثيقة الإضافات المعمارية والهندسية: **AI Learning Platform – Technical Architecture & Engineering Additions** (البنود `1` إلى `10` + المبادئ الهندسية العشرة الملزمة).
- **الحالة التنظيمية:** تدقيق تحليلي ومعماري فقط (**Read-Only Audit**) — لم يتم تعديل أي ملف تطبيقي، أو كتابة كود تنفيذي، أو تثبيت حزم، أو تنفيذ ترحيل قاعدة بيانات (`Migration`)، أو إنشاء خادم خلفي (`Backend`).
- **الحالة الحالية للمشروع الأساسي (`[Confirmed]`):** التطبيق مبني بـ Flutter / Dart (`^3.11.5`) بمعمارية **Offline-First** نظيفة ومفصولة الطبقات (`Riverpod` + `Repository Pattern` + `SQLite/Drift schemaVersion 2` + `FSRS-5`)، مع اجتياز التحليل الساكن (`flutter analyze --no-pub`: `0` مشاكل) واجتياز كامل الاختبارات الحالية (`52/52` اختبارًا).

---

## منهجية التصنيف المعرفي في هذا التقرير

لضمان الدقة الهندسية وعدم افتراض أي سلوك غير مثبت، جرى تصنيف كل فقرة وفق الوسوم الآتية:
- **`[Confirmed]`:** حقيقة مثبتة مباشرة من الكود المصدري أو ملفات الإعداد التي تم فحصها داخل المستودع أو من نص الوثيقتين المرجعيتين.
- **`[Inferred]`:** استنتاج هندسي مبني على البنية الحالية ويحتاج تحققًا تجريبيًا قبل الاعتماد النهائي (مثل دعم `FTS5` في `sqlite3_flutter_libs` على Android وWindows).
- **`[Proposed]`:** تصميم أو جدول أو عقد API أو اختيار تقني مقترح لتلبية متطلبات الوثيقتين ويخضع لاعتماد المالك.
- **`[Unknown]`:** قرار منتج/تشغيل مفتوح لم تحدده الوثيقتان ويحتاج اختيارًا صريحًا من المالك (مثل مزود استضافة الـ Gateway أو تأثير درجات الاختبار التفاعلي على جدول `FSRS-5`).

---

## 1. جرد وتدقيق المستودع الحالي (Repository Audit)

### 1.1 المكونات الحالية القابلة لإعادة الاستخدام (`[Confirmed]`)

| المسار الفعلي | الكلاس / الدالة | المسؤولية الحالية (`[Confirmed]`) | إمكانية إعادة الاستخدام (`Reuse`) | التغيير / التكامل المقترح (`[Proposed]`) | المخاطر والاعتماديات |
|---|---|---|---|---|---|
| [`mobile/lib/core/database/app_database.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/core/database/app_database.dart#L12-L89) | `AppDatabase`, `migration`, `_createIndexes()` | إدارة SQLite/Drift (`schemaVersion = 2`)، تفعيل `PRAGMA foreign_keys = ON` في `beforeOpen`، وفتح `flashcard_quiz_app.sqlite` عبر `NativeDatabase.createInBackground`. | **عالية جدًا** | رفع `schemaVersion` تدريجيًا عبر `onUpgrade` لإضافة جداول المعرفة والمهام والمحادثات والاختبارات وتوسعة البطاقات دون المساس بالجداول العشرة الحالية. | عدم ضبط `PRAGMA journal_mode = WAL` قد يسبب قفل SQLite عند تزامن الدراسة مع الكتابة الكثيفة للمقاطع؛ يُقترح تفعيله مع اختبارات الترحيل `v2 -> v3`. |
| [`mobile/lib/core/database/tables.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/core/database/tables.dart#L4-L179) | `Decks`, `Flashcards`, `CardMediaItems`, `FsrsStates`, `ReviewLogs`, `StudySessions`, `UserPreferences`, `SyncOutbox`, `SyncCursors`, `BackupRecords` | مخطط الجداول الأساسي مع علاقات المفاتيح الأجنبية (`CASCADE` / `SET NULL`) والحذف المنطقي (`deletedAt`). | **كاملة** | الإبقاء على `Flashcards` و`FsrsStates` كمصدر حقيقة وحيد، وإضافة جداول مرافقة اختيارية (`flashcard_metadata`, `card_source_links`) لدعم أنواع البطاقات التسعة والشرح ومراجع المصدر. | الإبقاء على `question`/`answer` في `Flashcards` ممتلئين دائمًا يضمن عدم كسر أي شاشة أو نسخة احتياطية قائمة. |
| [`mobile/lib/features/flashcards/domain/flashcard_item.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/flashcards/domain/flashcard_item.dart#L41-L107) | `FlashcardItem`, `CardMediaItem`, `MediaType` | يمثّل البطاقة حاليًا بحقول `question` و`answer` فقط مع `FsrsScheduleState` ومرفقات صور/صوت (`image`, `audio`). | **عالية** | إضافة حقول اختيارية (`metadata`: نوع البطاقة من الأنواع التسعة، الشرح `explanation`، الخيارات `optionsJson`، الصعوبة، اللغة، ومراجع المصدر) بقيم افتراضية تحافظ على توافق البطاقات اليدوية. | لا يؤثر على البطاقات المنشأة يدويًا دون ذكاء اصطناعي. |
| [`mobile/lib/features/flashcards/data/flashcard_repository.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/flashcards/data/flashcard_repository.dart#L11-L469) | `FlashcardRepository` (`watchFlashcards`, `createFlashcard`, `updateFlashcard`, `deleteFlashcard`) | CRUD كامل للبطاقات، تصفية المجموعات و`Uncategorized` (`''`)، إنشاء `FsrsStates`، وتغذية `SyncOutbox` ذريًا. | **كاملة** | إعادة استخدام `createFlashcard` (مع دعم `FlashcardMetadata` و`card_source_links` ضمن نفس المعاملة) لحفظ البطاقات المولّدة **بعد موافقة المستخدم فقط**. | يمنع أي مسار حفظ موازٍ للبطاقات، ويضمن دخول كل بطاقة معتمدة إلى `FSRS-5` فورًا. |
| [`mobile/lib/features/decks/data/deck_repository.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/decks/data/deck_repository.dart#L9-L285) | `DeckRepository` (`watchDecks`, `createDeck`, `deleteDeck`) | إدارة المجموعات وحساب أعداد البطاقات والمستحق منها لحظيًا. | **كاملة** | استدعاء `createDeck` مباشرة من شاشة مراجعة البطاقات المولّدة (البند 6: تحديد Deck موجود أو إنشاء Deck جديد) وربط المستندات والاختبارات بـ `deck_id`. | — |
| [`mobile/lib/features/spaced_repetition/domain/spaced_repetition_engine.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/spaced_repetition/domain/spaced_repetition_engine.dart#L5-L29) و[`fsrs5_engine.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/spaced_repetition/domain/fsrs5_engine.dart#L11-L344) | `SpacedRepetitionEngine`, `Fsrs5Engine` (`review`, `previewAll`, `retrievability`) | محرك Dart خالص لخوارزمية `FSRS-5` المثبتة (`fsrs-5` / `default-w19-v5`). | **كاملة دون تعديل** | استدعاؤه كما هو، وإتاحة قراءة `retrievability`, `stability`, `difficulty`, `lapses` لطبقة `AI Study Assistant Engine` لتحليل مستوى الإتقان. | **قيد إلزامي:** يُمنع تعديل معادلات FSRS-5 أو أوزانه. |
| [`mobile/lib/features/study/data/study_repository.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/study/data/study_repository.dart#L11-L189) | `StudyRepository` (`loadStudyCards`, `startSession`, `recordReview`) | إدارة جلسات الدراسة (`linear`, `fsrs_due`) وتسجيل المراجعات في `ReviewLogs`. | **عالية** | إعادة استخدامه كما هو؛ وتوفير بيانات `ReviewLogs` و`StudySessions` لتحليلات `AI Study Assistant` (مثل: البطاقات الأكثر خطأً هذا الأسبوع). | عزل `quiz_attempts` عن `ReviewLogs` مبدئيًا للحفاظ على نقاء منحنى `FSRS-5`. |
| [`mobile/lib/features/statistics/data/statistics_repository.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/statistics/data/statistics_repository.dart#L40-L157) | `StatisticsRepository` (`watchSummary`, `computeSummary`) | يحسب حاليًا الإجماليات الكلية فقط (`totalCards`, `dueToday`, `overdueCards`, توزيع التقييمات، ونشاط 14 يومًا). | **عالية كقاعدة + تحتاج توسعة استعلامات** | إضافة استعلامات تحليلية على مستوى البطاقة والمجموعة (`getMostMissedCards(days)`, `getDeckMasteryBreakdown()`, `getLowRetrievabilityCards()`) لتغذية **AI Study Assistant** (البند 7). | بدون هذه التوسعة، لا يمتلك المساعد حاليًا استعلامًا جاهزًا لـ *"ما البطاقات التي أخطأت فيها أكثر هذا الأسبوع؟"*. |
| [`mobile/lib/features/media/data/media_storage_service.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/media/data/media_storage_service.dart#L31-L261) | `MediaStorageService` (`importFile`, `validateBytes`, `_matchesMagicBytes`) | يحفظ صور البطاقات (`5MB`: jpg/jpeg/png/webp) وصوتياتها (`15MB`: **mp3/m4a/wav/ogg فقط**) عبر SHA-256 خارج SQLite. | **عالية كنموذج تصميمي** | إنشاء خدمة مستقلة `DocumentStorageService` للمستندات المستوردة تدعم **أحجامًا أكبر** وصيغ الوثيقة الكاملة (بما فيها **`.aac`** الناقصة حاليًا، و`pdf/docx/pptx/xlsx/txt/md/csv`). | **تطابق مهم مع الوثيقة #1:** `.aac` مذكورة في البند (1) غير موجودة حاليًا في `allowedAudioExtensions`. |
| [`mobile/lib/core/database/outbox_helper.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/core/database/outbox_helper.dart#L9-L29) | `enqueueOutboxEvent` | إيداع ذري لمهام متينة مع `idempotencyKey`. | **عالية كنمط** | اعتماد نفس النمط في جدول `ai_jobs` و`ai_job_items` لمدير مهام المعالجة (`Pause/Resume/Retry/Idempotency`). | إبقاء طابور الـ AI منفصلًا عن `SyncOutbox` لعدم تعطيل إشعارات مزامنة البطاقات. |
| [`mobile/lib/core/errors/app_exceptions.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/core/errors/app_exceptions.dart#L2-L30) | `AppException` | تسلسل استثناءات مغلق (`sealed`). | **كاملة** | توسيعه بـ `ExtractionException`, `AiGatewayException`, `QuotaExceededException`, `PaidModelBlockedException`, `QualityValidationException`. | — |
| [`mobile/lib/core/theme/app_theme.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/core/theme/app_theme.dart#L8-L324) + [`core/motion/`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/core/motion/motion.dart) + [`core/widgets/`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/core/widgets/app_skeletons.dart) | `AppTheme`, `SkeletonTheme`, `AppSemanticColors`, المكونات الفيزيائية | نظام الألوان الفاتح/الداكن ومكونات الحركة (مثل `LiveSearchBar`, `AnimatedStepper`, `OpticalGlassSurface`, `VoiceNoteVisualizer`, `HoldToDeleteButton`). | **كاملة** | إعادة استخدام المكونات عبر شاشات المولّد والاختبارات والمحادثة دون إعادة كتابتها. | الحفاظ على أداء `60 FPS` في قوائم المحادثة الطويلة. |
| [`mobile/lib/features/backup/data/google_drive_backup_service.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/backup/data/google_drive_backup_service.dart#L41-L224) | `GoogleDriveBackupService` | تكامل Google Sign-In OAuth 2.0 + `http`. | **متوسطة** | قابل للاستثمار إذا اعتُمِد تسجيل دخول Google لحماية طلبات `Secure AI Gateway`. | **ثغرة بيئة حالية (`[Confirmed]`):** عميل Google Cloud OAuth (`SHA-1`) غير مهيأ بعد في بيئة Android. |

---

### 1.2 المكونات التي تحتاج إلى تعديل (`[Confirmed]` في وضعها / `[Proposed]` في تعديلها)

| المسار الفعلي | الكلاس / الوظيفة | الوضع الحالي (`[Confirmed]`) | التعديل المقترح (`[Proposed]`) | مستوى المخاطرة |
|---|---|---|---|---|
| [`mobile/lib/app/app.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/app/app.dart#L33-L87) | `AppShell` | يضم `NavigationBar` بـ 4 تبويبات: `Study`, `Decks`, `Statistics`, `Settings`. | إعادة هيكلة التنقل لتغطية الأقسام الخمسة في البند (16): `Flashcards`, `AI Generator`, `Study Assistant`, `Interactive Quiz`, `AI Chat` مع إبقاء الوصول السريع إلى `Decks` و`Statistics` و`Settings` دون حذف أي شاشة قائمة. | **منخفضة** — يتطلب اختبار RTL/LTR على الشاشات الضيقة. |
| [`mobile/lib/app/providers.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/app/providers.dart#L20-L188) | مزودات Riverpod | تغطي حاليًا النواة الأساسية فقط. | إضافة مزودات طبقة المعرفة، والاستخراج الموحد، وإدارة المهام، وبوابة الأمان، ونواة AI المشتركة، والمحركات الأربعة دون تغيير عقود المزودات القائمة. | **منخفضة** |
| [`mobile/lib/core/database/app_database.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/core/database/app_database.dart#L35-L88) | `AppDatabase` (`schemaVersion = 2`) | ترحيل حتى `v2` فقط؛ ولا يفعّل `WAL` صراحة. | الترقية التدريجية عبر `onUpgrade` (`v3+`) + تفعيل `PRAGMA journal_mode = WAL;` في `beforeOpen` لدعم تزامن القراءة مع مهام الفهرسة الخلفية. | **متوسطة** — يتطلب اختبارات ترحيل فعلية. |
| [`mobile/lib/features/study/presentation/study_session_screen.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/study/presentation/study_session_screen.dart#L24-L709) | `StudySessionScreen` | يعرض وجه السؤال (`Question`) والجواب (`Answer`) فقط؛ لا يعرض خيارات `MCQ` أو حقل `Fill in the Blank` أو `Explanation` أو رابط المصدر. | توسعة تدرجية لعرض حقل **الشرح (`Explanation`)**، وبساطة التفاعل لأنواع البطاقات التسعة، وشارة **"المصدر الأصلي"** عند توفر `card_source_links` مع بقاء **التقييم `FSRS-5`** والوضع الخطي كما هما. | **متوسطة** — مع الحفاظ الصارم على جميع إصلاحات `FND-001` و`SVC-001`..`SVC-006`. |
| [`mobile/lib/features/flashcards/presentation/flashcard_form_screen.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/flashcards/presentation/flashcard_form_screen.dart) | `FlashcardFormScreen` | يدير السؤال والجواب والمجموعة ومرفقات الصورة/الصوت فقط. | إضافة إمكانية تحرير حقل الشرح (`Explanation`) أو معاينة نوع البطاقة ومرجع المصدر للبطاقات المولّدة دون تعقيد الإنشاء اليدوي السريع. | **منخفضة** |
| [`mobile/lib/features/sync/data/sync_diagnostics_repository.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/sync/data/sync_diagnostics_repository.dart#L75-L93) | `clearAllLocalData()` | يحذف 9 جداول + `media/` + `backups/`. | توسيعه لحذف جميع جداول المعرفة والمحادثات والاختبارات والوظائف + مجلد `documents/` + الفهارس عند اختيار مسح كافة البيانات (البند 14). | **متوسطة** |
| [`mobile/lib/features/backup/data/backup_service.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/backup/data/backup_service.dart#L37-L660) | `BackupService` (`1.0.0`) | يصدّر ويستورد المجموعات والبطاقات و`FSRS` والوسائط. | الإبقاء على التوافق مع `1.0.0`، وإضافة تصدير اختياري للبيانات الجديدة (`flashcard_metadata`, `card_source_links`) في `2.0.0` مع استبعاد الملفات الأصلية الثقيلة افتراضيًا أو جعلها خيارًا مستقلًا. | **منخفضة** |
| [`mobile/lib/features/settings/data/settings_repository.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/settings/data/settings_repository.dart#L46-L100) و`settings_tab.dart` | `SettingsRepository`, `SettingsTab` | إعدادات اللغة والمظهر و`FSRS` فقط. | إضافة لوحة إعدادات الذكاء الاصطناعي (البند 11 و14): اختيار المزود/النموذج المجاني، سياسة البديل، قفل `Free-Only Mode`، موافقة الإرسال السحابي، عداد التوكنز والاستهلاك، وإدارة حذف الملفات والمحادثات. | **منخفضة** |
| [`mobile/lib/core/localization/l10n/`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/core/localization/l10n/app_en.arb) و[`build.gradle.kts`](file:///E:/Flashcard%20Quiz%20App/mobile/android/app/build.gradle.kts#L51-L82) | ملفات الترجمة وإعدادات بناء Android | ترجمة النواة الحالية؛ و`isMinifyEnabled = false`. | توسيع `app_ar.arb`/`app_en.arb`؛ ومراجعة قواعد `R8/ProGuard` وحجم الـ APK عند إضافة محركات الاستخراج. | **منخفضة – متوسطة** |

---

### 1.3 المكونات الجديدة المطلوب إنشاؤها (`[Proposed]`)

تتألف المنظومة من **طبقة بنية تحتية مشتركة (`Shared Platform Core`)** وفوقها **الأقسام الأربعة الجديدة** إلى جانب `Flashcards`:

1. **`features/knowledge_base/` (`Document Knowledge Base` + `Content Coverage Analysis` + `Source Traceability`):**
   - `DocumentStorageService`: إدارة نسخ الملفات الأصلية ومجال الصيغ الكامل، وفحص البصمة `SHA-256` لمنع إعادة استيراد/استخراج الملف نفسه.
   - `DocumentKnowledgeRepository`: حفظ واستعلام المستندات، البنية الهرمية (`Sections`)، الكتل المستخرجة (`Blocks`)، المقاطع (`Chunks`)، مراجع المصادر الدقيقة (`Page`, `Slide`, `Speaker Notes`, `Sheet/Row`, `Paragraph`, `Audio Timestamp`)، وعدم إعادة الاستخراج دون حاجة.
   - `ContentCoverageAnalyzer`: ربط البطاقات والاختبارات المنتجة بالأقسام والموضوعات المكتشفة لقياس نسبة التغطية، كشف الأقسام غير المغطاة أو التي لم ينتج عنها مخرجات تعليمية، وتمكين استكمال التوليد للأجزاء المتبقية (دون استخدام أي خوارزمية لحذف محتوى الملف قبل التحليل الذكي).
2. **`features/extraction/` (`Unified Extraction Pipeline`):**
   - واجهة موحدة `DocumentExtractor` + موجه ملفات يدعم استيراد **عدة ملفات في عملية واحدة** (`Batch Import`).
   - المحولات المتخصصة المطلوبة وفق الوثيقتين:
     - `PdfExtractor` (استخراج نصي + كشف الصفحات المصورة وتوجيهها لـ OCR).
     - `DocxExtractor` (فقرات، عناوين، قوائم، جداول مع الترتيب).
     - `PptxExtractor` (نصوص الشرائح + **ملاحظات المحاضر `Speaker Notes`** + رقم الشريحة).
     - `XlsxExtractor` & `CsvExtractor` (أسماء الأوراق `Sheets`، الترويسات، الصفوف المهيكلة).
     - `TxtMarkdownExtractor` (المحافظة على تدرج العناوين `# / ##` والفقرات والقوائم).
     - `ImageOcrExtractor` (استخراج النص من `JPG / PNG / WEBP` + علامة `needsVisualAi` للرسوم/المخططات المعقدة).
     - `AudioTranscriptionExtractor` (تفريغ `MP3 / WAV / M4A / AAC / OGG` إلى نص مقطّع مع الطوابع الزمنية `startMs` / `endMs`).
     - `OptionalVisionAiExtractor` (استدعاء اختياري بموافقة المستخدم للمخططات والصور المعقدة فقط).
   - مخرج موحد `UnifiedExtractionResult` يحتوي: المحتوى، نوع العنصر، مصدره، الصفحة/الشريحة/الورقة/الزمن، `orderIndex`، حالة الاستخراج (`success | partial | needs_ocr | failed`)، التحذيرات والأخطاء، وتمييز المحتوى البصري الذي يحتاج تحليلًا إضافيًا.
3. **`features/nlp_rag/` (`Classical NLP` + `Hybrid Retrieval` + `RAG`):**
   - `ClassicalNlpProcessor`: تنفيذ الخوارزميات الـ 12 الواردة في البند (10) من الوثيقة #1:
     - *للتجهيز والتقطيع بدون فقد محتوى:* `Text Preprocessing`، `Sentence Segmentation`، `Text Chunking`، `Hierarchical Chunking`، `Overlapping Chunks`، `Regex & Rule-Based Extraction`.
     - *للفهرسة والتحليل وكشف التكرار (وليس لحذف محتوى قبل الذكاء الاصطناعي):* `TF-IDF`، `RAKE`، `TextRank`، `N-grams`، `Cosine Similarity`، `Jaccard Similarity`.
   - `HybridRetrievalEngine`: يجمع **`BM25` + `TF-IDF` + `Embeddings` + `Vector Search` + `Reciprocal Rank Fusion (RRF)` + `Reranking`** مع إرجاع نتائج موثقة بالمصادر ودعم الامتناع الصريح (`Abstention`) في الـ RAG عند انخفاض الأدلة عن عتبة الثقة.
4. **`features/ai_jobs/` (`AI Processing Job Manager`):**
   - طابور مهام دائم في SQLite يدير عمليات الاستخراج والتقطيع والفهرسة والتوليد والتحقق، مع دعم `Pause / Resume / Cancel / Retry Failed Chunks`، وحفظ مخرجات كل مرحلة مكتملة و`idempotencyKey` لكل خطوة لمنع تكرار استهلاك API بعد انقطاع الاتصال أو إعادة تشغيل التطبيق.
5. **`features/ai_core/` (`Shared AI Core` + `Multi-Provider` + `Quality Assurance` + `Gateway Client`):**
   - `SecureAiGatewayClient`: العميل الوحيد للشبكة نحو الخادم الوسيط (بلا مفاتيح API داخل APK).
   - `AiProviderRouter` & `ModelSelector` & `ProviderModelRegistry`: التمييز الدقيق (البند 11) بين التبديل إلى مزود آخر يدعم **نفس النموذج** وبين التبديل إلى **نموذج بديل** مع فحص قدراته (`ModelCapability`)، وفحص المجانية (`FreeModelVerifier`)، ومانع الانتقال للمدفوع (`FreeModeGuard` + `UserConsent`).
   - `ContextManager` & `PromptManager` & `UsageTokenManager` & `ErrorRetryHandler`.
   - `AiQualityAssuranceEngine`: التحقق المزدوج (برمجيًا ومقارنةً بنص المصدر لا بمجرد نموذج آخر): `Schema Validation`, `Source Grounding`, `Answer Verification`, `Duplicate Detection` (عبر `Jaccard / Cosine / Embeddings` ضد البطاقات الموجودة والجديدة), `Contradiction Detection`, `Coverage Analysis`, `Confidence Assessment`.
6. **المحركات المتخصصة الأربعة فوق النواة المشتركة (`Vertical Engines & UI`):**
   - **`features/ai_generator/` (`Flashcard Generation Engine` + UI):** رفع ملفات متعددة -> إعداد التوليد (اللغة، الصعوبة، العدد، الأنواع الـ 9، الموضوعات) -> متابعة التقدم والتغطية -> شاشة مراجعة تفاعلية (تعديل السؤال/الجواب/الشرح، حذف، إعادة توليد بطاقة مفردة، اختيار/إلغاء، تحديد أو إنشاء `Deck`) -> حفظ رسمي عبر `FlashcardRepository`.
   - **`features/ai_assistant/` (`Study Assistant Engine` + UI):** مساعد متصل بإحصاءات التطبيق (`StatisticsRepository` + `ReviewLogs` + `FsrsStates` + `quiz_attempts` + `DocumentKnowledgeBase`) يجيب عن الأسئلة الشخصية الدراسية (أكثر البطاقات خطأً، ملخص التقدم، نقاط القوة والضعف، اقتراح مراجعة، شرح/إعادة صياغة بطاقة، وتوليد بطاقات علاجية إضافية).
   - **`features/interactive_quiz/` (`Interactive Quiz Engine` + UI):** إنشاء اختبارات من `Deck` أو ملفات أو موضوعات محددة أو نقاط ضعف، بأنواع الأسئلة الستة (`Multiple Choice`, `True/False`, `Fill in the Blank`, `Q&A`, `Conceptual`, `Application`)، تصحيح تفاعلي مع شرح وتوثيق مصدري، حفظ المحاولات والدرجات، وتحليل الأخطاء مع إنشاء اختبار علاجي لاحق.
   - **`features/ai_chat/` (`AI Chat Engine` + UI):** محادثة تعليمية مستقلة وسريعة (تشبه ChatGPT بدون اشتراط رفع ملف مسبقًا)، بسياق متعدد الأدوار، وحفظ الجلسات، وبدء محادثة جديدة، وضبط الطول (مختصر/تفصيلي)، وخيار اختياري لتفعيل ملف/ملفات من المكتبة كمصدر `RAG`.
7. **الخادم الوسيط الخارجي (`Secure AI Gateway`):** خدمة Backend مستقلة لعزل مفاتيح `Gemini / Groq / OpenRouter` وإدارة الحصص والتوجيه والسياسة المجانية.

---

## 2. المعمارية الشاملة وتدفق البيانات (`Architecture & Data Flow`)

### 2.1 مخطط المعمارية الطبقية (`[Proposed]`)

```mermaid
flowchart TD
    Shell["AppShell Navigation (5 Learning Platform Sections)"]
    S1["1. Flashcards (Offline-First Core)"]
    S2["2. AI Flashcard Generator"]
    S3["3. AI Study Assistant"]
    S4["4. Interactive Quiz"]
    S5["5. AI Chat (Independent + Optional RAG)"]

    Shell --> S1
    Shell --> S2
    Shell --> S3
    Shell --> S4
    Shell --> S5

    subgraph CoreOffline["Existing Offline-First Core (Preserved Intact)"]
        Repo["FlashcardRepository / DeckRepository / StudyRepository / StatisticsRepository"]
        FSRS["Fsrs5Engine (fsrs-5)"]
        Media["MediaStorageService (Card Images and Audio)"]
        DB["SQLite + Drift (Single Source of Truth)"]
        Repo --> FSRS
        Repo --> Media
        Repo --> DB
    end

    subgraph SharedKnowledge["Shared Knowledge, Extraction and NLP Core (Local)"]
        Extract["Unified Extraction Pipeline (PDF, DOCX, PPTX+Notes, XLSX, CSV, TXT/MD, OCR, STT)"]
        Jobs["AI Processing Job Manager (Queue, Pause/Resume, Idempotency)"]
        NLP["Classical NLP (12 Algorithms + Coverage Analysis + Chunker)"]
        KB["Document Knowledge Base (Sections, Chunks, Source Traceability, BM25 + Vectors)"]
        Extract --> Jobs
        Jobs --> NLP
        NLP --> KB
        KB --> DB
    end

    subgraph SharedAI["Shared AI Core and Vertical Engines (Client)"]
        RAG["Hybrid RAG Engine (BM25 + TF-IDF + Vector Search + RRF + Reranking)"]
        QA["AI Quality Assurance (Schema, Grounding, Dedupe, Contradiction, Confidence)"]
        Router["Multi-Provider Router + Model Selector + FreeModeGuard + Usage Tracker"]
        GWClient["SecureAiGatewayClient (HTTPS / Zero API Keys)"]
        KB --> RAG
        QA --> RAG
        RAG --> Router
        Router --> GWClient
    end

    subgraph GatewayCloud["External Secure AI Gateway (Online Only)"]
        GW["Secure AI Gateway (Secrets Vault, App Attestation, Free Allowlist, Rate Limit)"]
        CloudAI["Google Gemini API / Groq API / OpenRouter API"]
        GW --> CloudAI
    end

    S1 --> Repo
    S2 -->|"Only After User Review and Approval"| Repo
    S2 --> Jobs
    S2 --> QA
    S3 --> Repo
    S3 --> RAG
    S3 --> Router
    S4 --> Repo
    S4 --> RAG
    S4 --> QA
    S5 --> RAG
    S5 --> Router
    GWClient --> GW
```

### 2.2 تدفق معالجة الملف وتوليد البطاقات والتحقق والاعتماد (`[Proposed]`)

```mermaid
sequenceDiagram
    actor User as User
    participant GenUI as AI Generator UI
    participant DocStore as DocumentStorageService
    participant Jobs as AiJobManager (SQLite)
    participant Pipe as UnifiedExtractionPipeline
    participant NLP as Classical NLP and Chunker
    participant KB as DocumentKnowledgeBase
    participant GW as Secure AI Gateway
    participant QA as AI Quality Assurance
    participant CardRepo as FlashcardRepository

    User->>GenUI: Select files + card types (9) + count + difficulty + language
    GenUI->>DocStore: Save local copy + SHA-256 hash
    DocStore-->>KB: Check existing hash (skip re-extraction if present)
    GenUI->>Jobs: Enqueue AI Job (idempotent step keys)
    Jobs->>Pipe: Extract text, tables, notes, OCR or audio timestamps in Isolate
    Pipe-->>KB: Store raw blocks + DocumentSections + SourceLocators
    Jobs->>NLP: Preprocess, hierarchical + overlapping chunking, TF-IDF/RAKE/TextRank tags
    Note over NLP: Zero content deleted before AI analysis
    NLP-->>KB: Persist DocumentChunks + BM25 index + initial topic coverage
    Jobs->>GW: Batch chunks + user params (FreeModeGuard verified)
    GW-->>Jobs: Return JSON drafts + token usage
    Jobs->>QA: Validate schema, check Source Grounding, Cosine/Jaccard dedupe vs Flashcards, Contradiction check
    QA-->>GenUI: Show validated drafts + Coverage % + Source Citations
    User->>GenUI: Edit Q/A/Explanation, regenerate card, or approve selected to Deck
    GenUI->>CardRepo: createFlashcard(...) + card_ai_metadata + card_source_links
    CardRepo-->>KB: Auto-initialize FsrsStates (FSRS-5) & update topic coverage %
```

---

## 3. التكامل مع قاعدة البيانات وتصميم التخزين والفهرسة (`Database, Storage & Indexing`)

### 3.1 مبادئ التكامل مع `SQLite/Drift` (`[Confirmed]` + `[Proposed]`)
1. **عدم إنشاء قاعدة بيانات موازية للبطاقات:** تستمر الجداول العشرة الحالية في [`tables.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/core/database/tables.dart) كما هي في `AppDatabase`، وتُضاف الجداول الجديدة في الترقية `schemaVersion = 3` ضمن نفس قاعدة البيانات.
2. **تغطية أنواع البطاقات التسعة والشرح دون كسر التوافق:**
   - تظل حقول `question` و`answer` في جدول `flashcards` ممتلئة دائمًا بالصيغة النصية الواضحة لكل بطاقة (بما يشمل ملء الفراغ، الصح/الخطأ، والمقارنات).
   - يضاف جدول مرافق `flashcard_metadata` بعلاقة `1:1` (`card_id PK FK -> flashcards.id ON DELETE CASCADE`) لتخزين `card_type` (من الأنواع الـ 9)، و`options_json` (لـ MCQ)، و`explanation` (لدعم ميزة "تعديل الشرح" في البند 6)، و`difficulty`، و`language`، دون إضافة أعباء ترحيل أو كسر للنسخ الاحتياطي `1.0.0`.
3. **حفظ الملفات الكبيرة خارج SQLite:** الملفات المستوردة الأصلية تُحفظ تحت `appDocuments/documents/originals/<sha256_prefix>_<uuid><ext>` (على غرار `MediaStorageService` `[Confirmed]`) مع عدم إرسال الملف الأصلي للسحابة متى كفى النص المستخرج (البند 14).
4. **استراتيجية الفهرسة الهجينة (`BM25 + Vector Search`):**
   - **الفهرس المعجمي:** `[Inferred]` التحقق من دعم `FTS5` داخل `sqlite3_flutter_libs: ^0.5.42` على Windows وAndroid. عند توفره يُنشأ `document_chunks_fts` مع نصوص منظفة عربيًا/إنجليزيًا لـ `BM25` سريع؛ وإلا يُستخدم جدول فهرسة معكوس + حساب `BM25/TF-IDF` داخل `Isolate`.
   - **الفهرس الدلالي (`Vector Search`):** تخزين متجهات `Float32List` مضغوطة كـ `BLOB` في `chunk_embeddings` وحساب التشابه (`Cosine Similarity`) داخل `Isolate` (سريع لأحجام مكتبات الدراسة الشخصية التي عادةً < 50,000 مقطع، وبدون إضافات C++ ثقيلة).
   - **دمج الترتيب (`Hybrid Retrieval + Reranking`):** دمج أعلى نتائج `BM25` + `TF-IDF` + `Vector Search` عبر `Reciprocal Rank Fusion (RRF)` ثم إعادة الترتيب (`Reranking` محليًا بالسمات البنيوية/التطابق أو سحابيًا عند الحاجة).
5. **سياسة الحذف وحماية البطاقات (`Retention Policy`):**
   - حذف مستند يزيل ملفه الأصلي ومقاطعه وفهارسه ومتجهاته ومهامه (`ON DELETE CASCADE`)، لكن **`card_source_links.document_id` يكون `ON DELETE SET NULL`** مع حفظ نسخة مختصرة (`document_title`, `source_locator_json`, `source_quote`) حتى **تبقى البطاقات المعتمدة ومعلومات مصدرها سليمة حتى لو حذف المستخدم الملف الأصلي لاحقًا**.

### 3.2 الجداول المقترحة (`[Proposed Schema v3 Tables]`)

```sql
-- 1) Document Knowledge Base & Source Traceability
CREATE TABLE documents (
  id TEXT PRIMARY KEY,
  deck_id TEXT NULL REFERENCES decks(id) ON DELETE SET NULL,
  title TEXT NOT NULL,
  original_name TEXT NOT NULL,
  file_ext TEXT NOT NULL,
  mime_type TEXT NOT NULL,
  size_bytes INTEGER NOT NULL,
  checksum_sha256 TEXT NOT NULL,
  local_path TEXT NOT NULL,
  extraction_status TEXT NOT NULL, -- 'pending'|'extracting'|'extracted'|'indexed'|'partial'|'failed'
  total_units INTEGER NOT NULL DEFAULT 0, -- pages, slides, sheets, or duration_sec
  warnings_json TEXT NULL,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  deleted_at INTEGER NULL
);
CREATE UNIQUE INDEX idx_documents_sha256_active ON documents (checksum_sha256) WHERE deleted_at IS NULL;

CREATE TABLE document_sections (
  id TEXT PRIMARY KEY,
  document_id TEXT NOT NULL REFERENCES documents(id) ON DELETE CASCADE,
  parent_section_id TEXT NULL REFERENCES document_sections(id) ON DELETE CASCADE,
  heading TEXT NOT NULL,
  level INTEGER NOT NULL,
  order_index INTEGER NOT NULL,
  start_unit INTEGER NULL,
  end_unit INTEGER NULL,
  keywords_json TEXT NULL, -- extracted via TF-IDF / RAKE / TextRank for topic discovery & coverage
  coverage_status TEXT NOT NULL DEFAULT 'uncovered' -- 'uncovered'|'partial'|'covered'
);

CREATE TABLE document_chunks (
  id TEXT PRIMARY KEY,
  document_id TEXT NOT NULL REFERENCES documents(id) ON DELETE CASCADE,
  section_id TEXT NULL REFERENCES document_sections(id) ON DELETE SET NULL,
  chunk_index INTEGER NOT NULL,
  content_type TEXT NOT NULL, -- 'text'|'table'|'heading'|'slide_note'|'ocr_text'|'transcript'|'visual_caption'
  raw_text TEXT NOT NULL,
  normalized_text TEXT NOT NULL,
  token_count_est INTEGER NOT NULL,
  source_locator_json TEXT NOT NULL, -- {"file":"..","page":4,"slide":null,"note":false,"sheet":null,"start_ms":null,"end_ms":null,"char_start":120,"char_end":840}
  extraction_confidence REAL NOT NULL DEFAULT 1.0,
  needs_visual_ai INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_chunks_doc_order ON document_chunks (document_id, chunk_index);

CREATE TABLE chunk_embeddings (
  chunk_id TEXT PRIMARY KEY REFERENCES document_chunks(id) ON DELETE CASCADE,
  model_id TEXT NOT NULL,
  dimensions INTEGER NOT NULL,
  vector_blob BLOB NOT NULL,
  created_at INTEGER NOT NULL
);

-- 2) Flashcard Extensions (9 Card Types + Explanation + Source Traceability)
CREATE TABLE flashcard_metadata (
  card_id TEXT PRIMARY KEY REFERENCES flashcards(id) ON DELETE CASCADE,
  card_type TEXT NOT NULL DEFAULT 'qa', -- 'qa'|'definition'|'mcq'|'true_false'|'fill_blank'|'comparison'|'list'|'concept'|'application'
  explanation TEXT NULL,
  options_json TEXT NULL,
  difficulty TEXT NULL, -- 'easy'|'medium'|'hard'
  language TEXT NULL
);

CREATE TABLE card_source_links (
  id TEXT PRIMARY KEY,
  card_id TEXT NOT NULL REFERENCES flashcards(id) ON DELETE CASCADE,
  document_id TEXT NULL REFERENCES documents(id) ON DELETE SET NULL,
  chunk_id TEXT NULL REFERENCES document_chunks(id) ON DELETE SET NULL,
  document_title_snapshot TEXT NOT NULL,
  source_locator_json TEXT NOT NULL,
  source_quote TEXT NOT NULL,
  created_at INTEGER NOT NULL
);

-- 3) AI Processing Job Manager
CREATE TABLE ai_jobs (
  id TEXT PRIMARY KEY,
  job_type TEXT NOT NULL, -- 'extract'|'embed'|'generate_cards'|'generate_quiz'|'study_analysis'
  document_id TEXT NULL REFERENCES documents(id) ON DELETE CASCADE,
  params_json TEXT NULL,
  status TEXT NOT NULL, -- 'queued'|'running'|'paused'|'completed'|'failed'|'cancelled'
  current_stage TEXT NOT NULL,
  total_steps INTEGER NOT NULL DEFAULT 0,
  completed_steps INTEGER NOT NULL DEFAULT 0,
  idempotency_key TEXT NOT NULL UNIQUE,
  provider_id TEXT NULL,
  model_id TEXT NULL,
  last_error TEXT NULL,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);

CREATE TABLE ai_job_items (
  id TEXT PRIMARY KEY,
  job_id TEXT NOT NULL REFERENCES ai_jobs(id) ON DELETE CASCADE,
  chunk_id TEXT NULL REFERENCES document_chunks(id) ON DELETE CASCADE,
  step_order INTEGER NOT NULL,
  status TEXT NOT NULL, -- 'pending'|'running'|'completed'|'failed'|'skipped'
  attempt_count INTEGER NOT NULL DEFAULT 0,
  idempotency_key TEXT NOT NULL UNIQUE,
  result_json TEXT NULL,
  error_message TEXT NULL,
  updated_at INTEGER NOT NULL
);

-- 4) Generated Card Drafts & Quality Assurance
CREATE TABLE generated_card_drafts (
  id TEXT PRIMARY KEY,
  job_id TEXT NOT NULL REFERENCES ai_jobs(id) ON DELETE CASCADE,
  document_id TEXT NULL REFERENCES documents(id) ON DELETE SET NULL,
  target_deck_id TEXT NULL REFERENCES decks(id) ON DELETE SET NULL,
  card_type TEXT NOT NULL,
  question TEXT NOT NULL,
  answer TEXT NOT NULL,
  explanation TEXT NULL,
  options_json TEXT NULL,
  difficulty TEXT NULL,
  language TEXT NULL,
  source_chunk_id TEXT NULL REFERENCES document_chunks(id) ON DELETE SET NULL,
  source_quote TEXT NULL,
  source_locator_json TEXT NULL,
  qa_status TEXT NOT NULL, -- 'pending'|'passed'|'warning'|'rejected'
  qa_report_json TEXT NOT NULL, -- schema, grounding, duplicate_score, contradiction_flag, confidence
  approval_status TEXT NOT NULL DEFAULT 'pending', -- 'pending'|'approved'|'edited_approved'|'dismissed'
  committed_card_id TEXT NULL REFERENCES flashcards(id) ON DELETE SET NULL,
  created_at INTEGER NOT NULL
);

-- 5) Interactive Quiz
CREATE TABLE quizzes (
  id TEXT PRIMARY KEY,
  title TEXT NOT NULL,
  source_type TEXT NOT NULL, -- 'deck'|'documents'|'weak_topics'|'hybrid'
  deck_id TEXT NULL REFERENCES decks(id) ON DELETE SET NULL,
  document_ids_json TEXT NULL,
  config_json TEXT NOT NULL, -- difficulty, question_types, count, topics
  created_at INTEGER NOT NULL
);

CREATE TABLE quiz_questions (
  id TEXT PRIMARY KEY,
  quiz_id TEXT NOT NULL REFERENCES quizzes(id) ON DELETE CASCADE,
  order_index INTEGER NOT NULL,
  question_type TEXT NOT NULL, -- 'mcq'|'true_false'|'fill_blank'|'qa'|'conceptual'|'application'
  prompt TEXT NOT NULL,
  options_json TEXT NULL,
  correct_answer TEXT NOT NULL,
  explanation TEXT NOT NULL,
  topic_tag TEXT NULL,
  source_card_id TEXT NULL REFERENCES flashcards(id) ON DELETE SET NULL,
  source_chunk_id TEXT NULL REFERENCES document_chunks(id) ON DELETE SET NULL,
  source_locator_json TEXT NULL,
  qa_report_json TEXT NULL
);

CREATE TABLE quiz_attempts (
  id TEXT PRIMARY KEY,
  quiz_id TEXT NOT NULL REFERENCES quizzes(id) ON DELETE CASCADE,
  started_at INTEGER NOT NULL,
  completed_at INTEGER NULL,
  score REAL NULL,
  total_questions INTEGER NOT NULL,
  correct_count INTEGER NOT NULL DEFAULT 0,
  weak_topics_json TEXT NULL
);

CREATE TABLE quiz_answers (
  id TEXT PRIMARY KEY,
  attempt_id TEXT NOT NULL REFERENCES quiz_attempts(id) ON DELETE CASCADE,
  question_id TEXT NOT NULL REFERENCES quiz_questions(id) ON DELETE CASCADE,
  user_answer TEXT NOT NULL,
  is_correct INTEGER NOT NULL,
  ai_feedback TEXT NULL,
  answered_at INTEGER NOT NULL
);

-- 6) AI Chat, Study Assistant & Usage Governance
CREATE TABLE ai_chat_threads (
  id TEXT PRIMARY KEY,
  mode TEXT NOT NULL, -- 'general_chat'|'doc_rag_chat'|'study_assistant'
  title TEXT NOT NULL,
  selected_document_ids_json TEXT NULL,
  selected_deck_id TEXT NULL REFERENCES decks(id) ON DELETE SET NULL,
  preferred_detail_level TEXT NOT NULL DEFAULT 'concise', -- 'concise'|'detailed'
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);

CREATE TABLE ai_chat_messages (
  id TEXT PRIMARY KEY,
  thread_id TEXT NOT NULL REFERENCES ai_chat_threads(id) ON DELETE CASCADE,
  role TEXT NOT NULL, -- 'user'|'assistant'|'system'
  content TEXT NOT NULL,
  citations_json TEXT NULL,
  abstained INTEGER NOT NULL DEFAULT 0,
  provider_id TEXT NULL,
  model_id TEXT NULL,
  prompt_tokens INTEGER NOT NULL DEFAULT 0,
  completion_tokens INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL
);

CREATE TABLE ai_usage_logs (
  id TEXT PRIMARY KEY,
  provider_id TEXT NOT NULL,
  model_id TEXT NOT NULL,
  is_free_tier INTEGER NOT NULL DEFAULT 1,
  feature_name TEXT NOT NULL, -- 'generator'|'assistant'|'quiz'|'chat'|'embeddings'|'vision_ocr'|'stt'
  prompt_tokens INTEGER NOT NULL DEFAULT 0,
  completion_tokens INTEGER NOT NULL DEFAULT 0,
  estimated_cost_usd REAL NOT NULL DEFAULT 0.0,
  status TEXT NOT NULL,
  error_code TEXT NULL,
  created_at INTEGER NOT NULL
);
```

---

## 4. المحافظة على Offline-First (`[Confirmed]` + `[Proposed]`)

| الوظيفة / القسم | متاح 100% دون إنترنت (`Offline`) | يتطلب اتصالًا بالإنترنت (`Online via Secure Gateway`) |
|---|---|---|
| **Flashcards / Decks / FSRS-5 / Media / JSON & ZIP Backup** | **نعم بالكامل (`[Confirmed]`)** | Google Drive Backup فقط (`[Confirmed]`) |
| **استيراد الملفات واستخراج النصوص والـ NLP والفهرسة (`BM25`)** | **نعم** لملفات `PDF/DOCX/PPTX/XLSX/CSV/TXT/MD`، و`OCR` إذا اعتمد محركًا محليًا. | `Vision AI` الاختياري للمخططات المعقدة و`Cloud STT` (أو OCR السحابي إن اعتُمد). |
| **AI Flashcard Generator** | تصفح المستندات، متابعة نسب التغطية، مراجعة وتعديل واعتماد المسودات الموجودة مسبقًا. | إرسال المقاطع لإنشاء مسودات جديدة أو إعادة توليد بطاقة (`Pause/Resume` يحفظ التقدم عند انقطاع الشبكة). |
| **AI Study Assistant** | عرض تقارير الضعف والإتقان المحسوبة محليًا من `StatisticsRepository` و`ReviewLogs`. | توليد التوصيات النصية والشروحات الذكية وإعادة الصياغة عبر AI. |
| **Interactive Quiz** | تشغيل جميع الاختبارات المحفوظة + توليد اختبارات محلية مباشرة من بطاقات `Flashcards` (MCQ/T-F/Q&A). | توليد اختبارات جديدة بالذكاء الاصطناعي من المستندات أو تصحيح الإجابات المقالية الحرة عبر AI. |
| **AI Chat** | قراءة المحادثات السابقة والاستشهادات والقفز للمستند المحلي. | إرسال استعلامات جديدة للمزودين السحابيين. |

---

## 5. مقارنة خيارات `Secure AI Gateway` (الوسيط الأمني) (`[Proposed]`)

| المعيار | الخيار A: **Cloudflare Workers** + D1 / KV | الخيار B: **Cloud Run (FastAPI / Go Container)** | الخيار C: **Supabase Edge Functions (Deno)** | الخيار D: **AWS Lambda + API Gateway / Vercel** |
|---|---|---|---|---|
| **عزل API Keys & Allowlist المجاني** | ممتاز (Encrypted Secrets) | ممتاز (GCP Secret Manager) | ممتاز (Supabase Secrets) | ممتاز (KMS / Env Secrets) |
| **دعم SSE Streaming للـ AI Chat** | أصيل وسريع | أصيل وسريع | مدعوم (بحدود وقت) | Lambda Streaming جيد؛ Vercel Hobby محدود المدة |
| **القدرة على المهام الأثقل (مثل وسيط Audio STT أو Vision)** | مقيد في الباقة المجانية بـ **CPU Time ~10ms** (مناسب للوساطة والبث فقط) | **مرن حتى 15–60 دقيقة** ويتعامل براحة مع ملفات الصوت المقطعة أو الـ Multipart | جيد للطلبات الخفيفة؛ مقيد الذاكرة/الزمن بالخطة المجانية | Lambda حتى 15 دقيقة؛ إدارته أثقل من Cloud Run |
| **التكلفة المبدئية (Free Tier)** | سخية جدًا بدون بطاقة بنكية في البدء الأساسي | حصة مجانية شهرية جيدة (تتطلب تفعيل الفوترة عادة) | مجانية شهرية مناسبة للبداية | Lambda 1M طلب/شهر (12 شهرًا/مجانية محدودة) |
| **تتبع الحصص وتعدد المزودين (`Gemini / Groq / OpenRouter`)** | D1/KV مدمجة بسهولة | يحتاج Postgres/Redis خارجي للحصص الدقيقة | Postgres مدمج جاهز | يحتاج DynamoDB / Upstash |
| **التوصية المبدئية (`[Proposed]`)** | **الأنسب كبوابة سريعة مجانية** إذا اقتصر الـ Gateway على تمرير النص/الصور المصغرة/الصوت المقطع للمزودين عبر Stream/Proxy. | **الأنسب** إذا تقرر وجود معالجة وسائط/تقسيم صوت أو منطق بايثون على الخادم نفسه. | خيار وسط عملي إذا احتجت Auth + Postgres في حزمة واحدة. | غير مفضل مبدئيًا لتعقيد الإعداد أو ضيق حدود Vercel المجاني. |

---

## 6. عقود الواجهة البرمجية (`Proposed API Contracts`)

### 6.1 نقاط النهاية المقترحة (`REST + SSE via SecureAiGatewayClient`)
- `GET /v1/models` — جلب قائمة النماذج المجانية النشطة، قدراتها (`supportsJson`, `supportsVision`, `supportsAudio`, `contextWindow`), وحصصها.
- `POST /v1/ai/generate-cards` — توليد دفعة بطاقات بصيغة JSON صارمة مرتبطة بـ `chunk_id`.
- `POST /v1/ai/generate-quiz` — توليد أسئلة اختبار تفاعلي أو تقييم إجابة قصيرة.
- `POST /v1/ai/embeddings` — توليد متجهات دلالية لمقاطع المستندات.
- `POST /v1/ai/chat` — محادثة تعليمية و`Study Assistant` و`RAG` (يدعم البث `SSE`).
- `POST /v1/ai/transcribe` / `POST /v1/ai/vision-extract` — نقاط اختيارية تُفعل فقط بموافقة صريحة للوسائط التي تعذر استخراجها محليًا.

### 6.2 سياسة التحويل ومنع المدفوع في العقد (`Contract Enforcement`)
```json
{
  "request_id": "idempotency-uuid-v4",
  "feature": "flashcard_generator",
  "policy": {
    "free_only": true,
    "allow_paid_upgrade": false,
    "user_consent_paid_id": null,
    "allow_cross_model_fallback": true
  },
  "routing": {
    "primary": { "provider": "gemini", "model": "gemini-2.0-flash" },
    "same_model_alternatives": [],
    "different_model_fallbacks": [
      { "provider": "groq", "model": "llama-3.3-70b-versatile" },
      { "provider": "openrouter", "model": "meta-llama/llama-3.3-70b-instruct:free" }
    ]
  }
}
```
- **التمييز المنفّذ (البند 11):** يفحص الخادم أولًا البدائل التي تدعم **نفس النموذج** عند تعطل مزود معين (إن وجدت)، ولا ينتقل إلى **نموذج مختلف** إلا إذا سمح العميل (`allow_cross_model_fallback`) وكان النموذج البديل مستوفيًا للقدرة المطلوبة وموسومًا `is_free_tier = true` في السجل الخادمي، مع إرجاع حقل `fallback_reason` و`model_changed: true` لتوثيقه للمستخدم.

---

## 7. الحزم والتبعيات وتوافقها مع البيئة الحالية (`[Confirmed]` + `[Proposed]`)

| الوظيفة المطلوبة (البند 10) | الوضع الحالي في [`pubspec.yaml`](file:///E:/Flashcard%20Quiz%20App/mobile/pubspec.yaml#L9-L36) | الحزم / الخيارات المقترحة (`[Proposed]`) | التوافق وملاحظات الحسم |
|---|---|---|---|
| **الشبكة والنسخ وفك الضغط والبصمات** | `http ^1.5.0`, `archive ^4.0.7`, `crypto ^3.0.6`, `file_picker ^10.3.3`, `drift ^2.28.2`, `sqlite3 ^2.9.4` | لا يلزم استبدالها — **تُعاد استخدامها مباشرة** | متوافقة 100% (`Dart ^3.11.5`, `minSdk 24`). |
| **DOCX / PPTX (مع Notes) / XLSX / CSV / TXT / MD** | `archive ^4.0.7` موجودة | إضافة `xml` + `csv` (`Pure Dart`) | فك حزم ZIP وتفسير XML لـ Word وPowerPoint (`ppt/slides/*.xml` + `ppt/notesSlides/*.xml`) وExcel بالـ Pure Dart يعمل على الهاتف وفي اختبارات Windows بلا أي تبعيات أصلية. |
| **PDF Parser + كشف الصفحات المصورة** | غير متوفر | **`pdfrx`** *(مفتوح المصدر عبر PDFium لاستخراج النص + تصيير الصفحات المصورة عند غياب النص)* أو `syncfusion_flutter_pdf` *(تحذير: ترخيص تجاري مقيد)* | يفضل **`pdfrx`** لتفادي القيود التجارية ولقدرته المزدوجة (نص + صورة للـ OCR عند الصفحات الممسوحة). |
| **OCR للصور (`JPG/PNG/WEBP`) والصفحات المصورة** | غير متوفر | 1) محليًا: `google_mlkit_text_recognition` (لاتيني قوي؛ **ضعيف/غير مدعوم عربيًا قياسيًا**) أو `flutter_tesseract_ocr` (`ara+eng`, يضيف ~15–25MB لبيانات اللغة).<br>2) أو عبر Gateway (`Gemini Vision Free`) بموافقة المستخدم. | **قرار حرج يجب حسمه قبل التنفيذ** بسبب أولوية اللغة العربية في التطبيق. |
| **Speech-to-Text (`MP3/WAV/M4A/AAC/OGG`)** | غير متوفر | إرسال الصوت المقطّع عبر **Secure Gateway** إلى نموذج STT مجاني (`Groq Whisper Free`) بموافقة صريحة، بدل تضمين نماذج Whisper محلية (+40–150MB في APK). | متسق مع البند (10/ثالثًا: `Speech-to-Text API`) ومع البند (15: عدم تشغيل نماذج ضخمة محليًا على الهاتف). |
| **تخزين توكن الجلسة وحالة الشبكة** | غير متوفر | `flutter_secure_storage` + `connectivity_plus` | متوافق مع `minSdk 24` و`Java 17`. |

---

## 8. مخاطر الأداء والتخزين والأمان والتكلفة (`Risk Matrix`)

1. **مخاطر الأداء والذاكرة (`Isolates & WAL`):**
   - تنفيذ Extraction وNLP وBM25 وVector Scoring داخل `Isolate` مع معالجة تدريجية صفحة بصفحة لتفادي OOM في ملفات PDF/PPTX الكبيرة والحفاظ على `60 FPS`.
   - تفعيل `PRAGMA journal_mode = WAL` وكتابة الدفعات في SQLite بشكل متدرج لتجنب تجميد `StudySessionScreen` أثناء الفهرسة الخلفية.
2. **مخاطر الجودة والهلوسة (`AI QA`):**
   - اشتراط وجود `source_chunk_id` واقتباس داعم لكل بطاقة/إجابة معتمدة على ملف، والتحقق منها محليًا في النص الفعلي المستخرج (`Substring / Fuzzy Token Containment`) وليس الاعتماد على AI فقط، وحساب التكرار ضد بطاقات `flashcards` القائمة بـ `Jaccard + Cosine + Embeddings`.
3. **مخاطر الأمان والخصوصية:**
   - عزل كامل للمفاتيح في `Secure AI Gateway` مع `Play Integrity / App Attestation` و`Rate Limiting`.
   - إرسال **النص المستخرج فقط بدل الملف الأصلي** (البند 14) بعد موافقة واضحة، ودعم حذف الملفات والمحادثات من الجذر في `SyncDiagnosticsRepository.clearAllLocalData`.
4. **مخاطر التكلفة والنماذج المجانية:**
   - تحقق مزدوج (`Client FreeModeGuard` + `Server Free Allowlist`) يوقف الطلب بخطأ واضح عند نفاد النماذج المجانية ولا يبدّل إلى نموذج مدفوع أبدًا إلا بتوقيع موافقة صريحة من المستخدم.

---

## 9. خطة التنفيذ المرحلية ومعايير القبول (`Phased Execution & Acceptance Criteria`)

| المرحلة | النطاق والأهداف | معايير القبول القابلة للقياس (`Acceptance Criteria` — تغطي معايير البند 10) |
|---|---|---|
| **المرحلة 0** | حسم القرارات المعمارية المفتوحة + التحقق المخبري من `SQLite FTS5` وتجربة مزودي AI المجانيين وحدودهم. | اعتماد المالك للقرارات، وثبوت عمل `FTS5` أو اعتماد خطة `BM25` البديلة، وتوثيق جدول النماذج المجانية الحية. |
| **المرحلة 1** | ترقية `AppDatabase` (`v2 -> v3` + `WAL`) + `DocumentKnowledgeBase` + `UnifiedExtractionPipeline` (`PDF/DOCX/PPTX+Notes/XLSX/CSV/TXT/MD`) + تحديث `clearAllLocalData`. | **Database & Extraction Tests:** نجاح ترحيل قاعدة بيانات حالية دون فقد أي بطاقة؛ استخراج 100% من نصوص/ملاحظات/جداول ملفات عربية وإنجليزية اختبارية مع `SourceReferences` وبصمة `SHA-256`. |
| **المرحلة 2** | `ClassicalNlpProcessor` (الخوارزميات الـ 12) + `ContentCoverageAnalyzer` + فهرسة `BM25` + `AiJobManager` (`Pause/Resume/Cancel/Retry/Idempotency`). | **Chunking, Traceability & Job Recovery Tests:** صفر فقدان محتوى بين المستخرج والمقاطع؛ وعند قطع العملية قسريًا في منتصف مهمة، تستأنف دون إعادة تنفيذ أي `ai_job_item` مكتمل (`0` طلبات مكررة). |
| **المرحلة 3** | بناء ونشر `Secure AI Gateway` + بناء `Shared AI Core` داخل التطبيق (`Router`, `ModelSelector`, `FreeModeGuard`, `UsageTracker`). | **Security, Free Mode & Provider Failure Tests:** `0` مفاتيح API داخل APK المفكك؛ توقف الطلب ومنع الدفع عند محاكاة استنفاد المجاني؛ التحول السلس بين بدائل المجاني عند فشل المزود الأول. |
| **المرحلة 4** | بناء `AI Flashcard Generator` (الأنواع الـ 9) + `AI Quality Assurance` + التكامل مع `FlashcardRepository` و`FSRS-5` و`StudySessionScreen`. | **AI Quality & Integration Tests:** رفض المخرجات المختلقة/غير الموثقة بالمصدر؛ حفظ البطاقات المعتمدة ينشئ `FsrsStates` وتظهر وتُذاكر `Offline` بالكامل. |
| **المرحلة 5** | دمج `OCR` للصور/PDF المصورة و`Speech-to-Text` (`MP3/WAV/M4A/AAC/OGG`) + اختياري `Vision AI`. | **OCR & STT Tests:** تفريغ ملفات صوتية بـ 5 صيغ متضمناً `.aac` مع حفظ الطوابع الزمنية، واستخراج نصوص عربية/إنجليزية من صور مع التمييز الصريح للمحتوى البصري المعقد. |
| **المرحلة 6** | بناء `Hybrid RAG` (`BM25 + TF-IDF + Embeddings + Vector + Reranking`) + `AI Chat` المستقل + `AI Study Assistant` وتوسعة `StatisticsRepository`. | **RAG, Abstention & Offline-First Tests:** استرجاع المقطع المصدري في Top-5؛ امتناع موثق عند أسئلة خارج المستند؛ استعلام `"أكثر البطاقات خطأً هذا الأسبوع"` يطابق `ReviewLogs` الفعلي؛ وبقاء المذاكرة الأساسية 100% عاملة دون إنترنت. |
| **المرحلة 7** | بناء `Interactive Quiz` (الأنواع الستة + التحليل الموجه للضعف) + توسيع `AppShell` النهائي + اختبارات الأداء والـ E2E على الهاتف الفعلي. | **Performance & E2E Acceptance:** استقرار `60 FPS` دون OOM في Isolate، `flutter analyze = 0` مشاكل، واجتياز جميع الاختبارات الآلية والجهاز الفعلي (`Android`). |

---

## 10. التوصية النهائية والقرارات المطلوبة منك قبل التنفيذ

1. **مدى جاهزية المشروع للتوسعة:** **جاهز بدرجة عالية جدًا**؛ البنية الحالية نظيفة ومعزولة (`Repository + Riverpod + SQLite/Drift + FSRS-5`) وتحتوي مسبقًا على `52/52` اختبارًا ناجحًا، ما يجعل التوسعة بالمنظومة الجديدة آمنة ومنخفضة المخاطر.
2. **التصميم المعماري الأنسب:** **بنية هجينة (`Offline-First Client + Thin Secure AI Gateway`)** تجعل كل التخزين والاستخراج النصي والـ `Classical NLP` والـ `BM25` و`FSRS-5` والبطاقات والاختبارات المحفوظة محلية على الجهاز، وتمرر فقط مهام التوليد والـ `Embeddings` والـ `Chat` والوسائط الصعبة عبر البوابة الآمنة.
3. **القرارات التي تحتاج إلى اعتماد صريح منك (`[Unknown]` في الوثيقتين):**
   - **خيار استضافة `Secure AI Gateway`:** هل تعتمد **Cloudflare Workers** (الأخف والأكثر مجانية) أم **Cloud Run Container** (أفضل إذا تضمنت المهام تقسيم/وساطة صوت وصور عبر الخادم)؟
   - **هوية التنقل النهائي في `AppShell`:** هل تعتمد شريط تنقل بـ **5 تبويبات** مطابقة لجدول البند (16) (`Flashcards`, `AI Generator`, `Study Assistant`, `Interactive Quiz`, `AI Chat` مع وصول علوي أو مدمج لـ `Decks/Stats/Settings`)، أم الإبقاء على `Decks` كتَبويب أساسي ووضع أدوات الـ AI تحت مركز موحد؟
   - **حسم OCR العربي للصور/PDF المصوّر:** هل نعتمد `Vision AI` مجانيًا عبر البوابة (مثل `Gemini Vision Free` بموافقة المستخدم، أعلى دقة للعربية و0MB زيادة على التطبيق) مع `ML Kit` لللاتيني المحلي، أم نضيف `Tesseract` المحلي (`~15-25MB`) لضمان OCR عربي Offline؟
   - **علاقة نتائج `Interactive Quiz` بـ `FSRS-5`:** هل تبقى درجات ونتائج الاختبارات مستقلة في `quiz_attempts` وتغذي `AI Study Assistant` فقط دون تعديل جدولة `FsrsStates`، أم ترغب بخيار يحدّث FSRS؟ *(التوصية الهندسية: إبقاؤها مستقلة لحماية دقة FSRS-5).*
   - **مصادقة مستخدمي الـ Gateway:** هل نبدأ بتوثيق التطبيق/الجهاز (`Play Integrity / Session Token`) دون إجبار المستخدم على تسجيل الدخول، أم تشترط `Google Sign-In`؟
   - **الترتيب الأولوي لتنفيذ المراحل:** اعتماد الترتيب المتسلسل (`0 -> 7`) أو تحديد أولوية خاصة لأي قسم.
4. **المخاطر التي يجب حلها قبل البرمجة:**
   - التحقق التجريبي من توفر **`FTS5`** على ثنائيات SQLite الخاصة بـ Windows وAndroid، وإضافة `PRAGMA journal_mode = WAL`.
   - حسم خيار الـ Gateway وسياسة الحماية (`App Attestation + Rate Limiting`).
   - التحقق الحي من حصص وسقوف النماذج المجانية في `Gemini / Groq / OpenRouter` وتثبيت أبعاد الـ `Embeddings`.
   - استبعاد أي حزمة PDF مقيدة تجاريًا (مثل `Syncfusion`) لصالح بديل مفتوح مناسب (مثل `pdfrx`).
