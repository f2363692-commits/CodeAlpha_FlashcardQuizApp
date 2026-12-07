# ARCHITECTURE DECISIONS AND FINAL RECOMMENDATIONS
## AI-Powered Learning Platform Expansion for Flashcard Quiz App

- **تاريخ التحديث:** `2026-12-06` (Revision 4 — التدقيق النهائي لسلامة التوثيق، فصل معايير الاستخراج، تحقق مستوى أمان Keystore، وفصل قرار واجهة AppShell عن المرحلة 1)
- **نطاق المنصة المعتمد (`Platform Scope — Approved`):** **Android فقط** كمنصة إنتاج مستهدفة. نظام `Windows` مخصص لبيئة التطوير والاختبارات المحلية الداخلية فقط ولا يُعد منصة إنتاج، ولا تُنفّذ له مصادقة أو أمان إنتاجي أو مخرجات إطلاق.
- **المراجع التدقيقية:**
  - [`AI_LEARNING_PLATFORM_REPOSITORY_AUDIT_AND_ARCHITECTURE.md`](file:///E:/Flashcard%20Quiz%20App/docs/architecture/AI_LEARNING_PLATFORM_REPOSITORY_AUDIT_AND_ARCHITECTURE.md)
  - [`00_PHASE0_EXECUTIVE_SUMMARY_AND_RECOMMENDATIONS.md`](file:///E:/Flashcard%20Quiz%20App/docs/architecture/phase0/00_PHASE0_EXECUTIVE_SUMMARY_AND_RECOMMENDATIONS.md)
  - [`PHASE0_DOCUMENTATION_INTEGRITY_AUDIT.md`](file:///E:/Flashcard%20Quiz%20App/docs/architecture/phase0/PHASE0_DOCUMENTATION_INTEGRITY_AUDIT.md)
  - [`PHASE0_FINAL_EVIDENCE_GAP_AND_PHASE1_READINESS_REPORT.md`](file:///E:/Flashcard%20Quiz%20App/docs/architecture/phase0/PHASE0_FINAL_EVIDENCE_GAP_AND_PHASE1_READINESS_REPORT.md)
  - [`PHASE1_FINAL_ACCEPTANCE_CRITERIA.md`](file:///E:/Flashcard%20Quiz%20App/docs/architecture/phase0/PHASE1_FINAL_ACCEPTANCE_CRITERIA.md)
- **الحالة التنظيمية:** توثيق وتدقيق معماري فقط — لم يُعدّل أي كود في `mobile/`، ولم تُثبّت حزم، ولم تُنفّذ Migrations، ولم يُنشر أي Backend.

---

## 1. جدول حالة متطلبات المرحلة 0 والقرارات (`Completed / Partially Completed / Deferred / Unresolved`)

| المتطلب / القرار | التصنيف الفعلي | الوضع والأدلة الدقيقة |
|---|---|---|
| **قرار المنصة (`Android Only`)** | **`Completed` (`Approved`)** | الإنتاج محصور في Android؛ وWindows للتطوير والاختبارات الداخلية فقط. |
| **عزل `Interactive Quiz` عن `FSRS-5`** | **`Completed` (`Approved`)** | النتائج تبقى في `quiz_attempts` / `quiz_answers` دون تعديل `FsrsStates` أو `ReviewLogs`. |
| **دعم `.aac` في `DocumentStorageService` فقط** | **`Completed` (`Approved`)** | تبقى [`MediaStorageService`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/media/data/media_storage_service.dart) وحدود مرفقات البطاقات الحالية دون تغيير. |
| **SQLite `FTS5` و`WAL` و`BM25 Parity`** | **`Completed (FTS5/WAL on Android & Windows)` / `Parity on Android in Phase 2`** | **Android (`SM-S928B`):** تم التحقق التشغيلي الحي في المرحلة 1 (`SQLite 3.52.0`، `enable_fts5=1`، `bm25` عربي/إنجليزي، `journal_mode=wal`، و`v2 -> v3` بـ `0` أخطاء FK). **Windows:** مُتحقق تشغيليًا (`sqlite3 3.51.0`، تطابق `5/5` عربي/إنجليزي). |
| **قياس مسح المتجهات (`Pure Dart Float32 Vector Scan`)** | **`Partially Completed`** | أُجري على **Windows Host فقط** (حساب ضرب نقطي بالذاكرة فقط: `15/28/58 ms` لـ 10 آلاف متجه). **لا يُثبت أداء Android الفعلي** (قراءة SQLite BLOB، فك الترميز، الذاكرة، وARM64 مؤجلة للمرحلة 6). |
| **`Cloudflare Workers + D1/KV` (`Secure AI Gateway`)** | **`Partially Completed` (`Documented Feasibility Only`)** | مراجعة وثائقية فقط (`0` تجارب حية). اُكتشف أن KV محدود بـ `1,000` كتابة/يوم (للكاش فقط) بينما D1 يوفر `100,000` صف كتابة/يوم. **التحقق التشغيلي مؤجل للمرحلة 3** (يشمل ذرية D1 والسباق المتزامن وميزانية الكتابة وخطر بث الصوت الكبير). |
| **أمان Android (`Play Integrity` + `Native Android Keystore`)** | **`Partially Completed` (`Design Finalized / Runtime Deferred`)** | حُدّدت أحكام الإنتاج بدقة (`PLAY_RECOGNIZED` + `MEETS_DEVICE_INTEGRITY`؛ رفض `MEETS_BASIC_INTEGRITY` وحده) وتنفيذ `Kotlin MethodChannel` عبر `AndroidKeyStore` (`EC P-256` / `SHA256withECDSA`) مع شرط التحقق البرمجي من مستوى أمان المفتاح (`StrongBox` مقابل `TEE` مقابل `Software`) في المرحلة 3 (ليس عائقًا للمرحلة 1). |
| **مزودو AI الأربعة (`Google AI Studio`, `OpenRouter`, `Groq`, `UnoRouter`)** | **`Partially Completed` / `Deferred`** | وُثّق `Google AI Studio` و`OpenRouter` نظريًا (بانتظار فحص حي في المرحلة 3). **`Groq Whisper` و`UnoRouter` مصنّفان `UNVERIFIED`** لوضع المجاني الصارم حتى الإثبات الحي في المرحلة 3. |
| **مقارنة `OCR` العربي/الإنجليزي (`Tesseract` vs `ML Kit` vs `Gemini Vision`)** | **`Deferred` (المرحلة 5)** | تأكد وثائقيًا عدم دعم `ML Kit` للعربية محليًا، وحجم `tessdata_fast` (`~1.4–1.5 MB`). القياس الفعلي (`CER/WER`) مؤجل للمرحلة 5 ومستثنى من المرحلة 1. |
| **اختيار نموذج `Embeddings` وفحص التطبيع `L2`** | **`Deferred` (المرحلة 6)** | `embedding_spaces` مرنة الأبعاد؛ وفرضية التطبيع اليدوي لـ `gemini-embedding-001` (`768/1536`) مصنّفة **`HYPOTHESIS`** تتطلب قياس الأبعاد `dim` ومعيار الطول الإقليدي `‖v‖₂` من استجابة API حية قبل تثبيت القاعدة في المرحلة 6. |
| **توزيع وصول `Decks` و`Statistics` و`Settings` داخل `AppShell` (5 أقسام)** | **`UNRESOLVED` (مؤجل لمرحلة بناء `AppShell`)** | الأقسام الخمسة معتمدة مبدئيًا، بينما نمط الوصول في الواجهة إلى `Decks` و`Statistics` و`Settings` يبقى غير محسوم حتى مرحلة تنفيذ `AppShell`، **ولا يُعد عائقًا أمام بدء المرحلة 1** (قاعدة البيانات المحلية والاستخراج البنيوي). |

---

## 2. تفاصيل القرارات المعمارية المحدّثة (`ADRs`)

| القرار | التوصية المعمارية المعتمدة | الحالة الدقيقة | الشروط والمخاطر |
|---|---|---|---|
| **`ADR-01`: البنية الكلية** | `Offline-First Hybrid Client (Android Only)` + `Thin Secure AI Gateway` | **معتمد مبدئيًا** | بقاء المذاكرة الأساسية و`FSRS-5` والبطاقات والاختبارات المحفوظة 100% دون إنترنت. |
| **`ADR-02`: تكامل البطاقات وحماية المصادر** | `FlashcardRepository` + `flashcard_metadata` (`1:1`) + `card_source_links` (`ON DELETE SET NULL` + Snapshots) | **معتمد مبدئيًا** | حذف أي مستند يحفظ البطاقات المعتمدة و`FsrsStates` ومصادرها المقروءة بالكامل دون فقد. |
| **`ADR-03`: تنقل `AppShell`** | 5 أقسام رئيسية (`Flashcards`, `AI Generator`, `Study Assistant`, `Interactive Quiz`, `AI Chat`) | **الأقسام معتمدة / وصول `Decks-Stats-Settings` `UNRESOLVED` (مؤجل لمرحلة `AppShell`)** | يُحسم عند مرحلة تنفيذ واجهة `AppShell` دون حذف أي وظيفة قائمة، ولا يوقف عمل المرحلة 1 المحلي. |
| **`ADR-04`: `Secure AI Gateway`** | **Cloudflare Workers + D1 (Quotas/Logs) + KV (Read Cache Only)** (`Cloud Run` احتياطي) | **`Documented Feasibility Only` (تحقق تشغيلي في المرحلة 3)** | **ممنوع** استخدام KV لكتابة عدادات Rate Limit (`1,000 writes/day`). بث الصوت الكبير تحت حد `10 ms CPU` يظل **خطرًا تشغيليًا غير مُثبت**. |
| **`ADR-05`: أمان Android (`Play Integrity` + `Android Keystore`)** | **1) `Play Integrity`:** قبول `PLAY_RECOGNIZED` + `MEETS_DEVICE_INTEGRITY` فقط في الإنتاج (رفض `MEETS_BASIC_INTEGRITY` وحده).<br>**2) المفاتيح والتوقيع:** `Kotlin MethodChannel` عبر `KeyPairGenerator("EC", "AndroidKeyStore")` (`P-256`, StrongBox/TEE) + `Signature("SHA256withECDSA")`.<br>**3) التحقق من مستوى أمان المفتاح (المرحلة 3):** فحص فعلي عبر `KeyInfo.getSecurityLevel()` (API `>= 31`) أو `isInsideSecureHardware()` / Key Attestation للتمييز بين `StrongBox` و`TEE` و`Software`، وعدم ادعاء الحماية العتادية بلا تحقق.<br>**4) `flutter_secure_storage`:** لحفظ `Short-Lived JWT` فقط. | **التصميم معتمد / التنفيذ في المرحلة 3 (ليس عائقًا للمرحلة 1)** | لا يُبنى أي أمان إنتاجي لـ Windows؛ وتستخدم الاختبارات `FakeAttestationProvider`. يتطلب الإنتاج `Release Keystore` وPlay Console. |
| **`ADR-06`: محرك البحث المعجمي (`BM25`)** | واجهة `LexicalSearchEngine`: `SqliteFts5` عند التوفر + `DartBm25TableLexicalEngine` كبديل محمول | **مكتمل ومُثبت تشغيليًا على Android (`SM-S928B`) وWindows في المرحلة 2** | تم التحقق الحي على `SM-S928B` (`fts5_bm25_parity_match: true`) عربيًا ومختلطًا مع `sourceLocator` متطابق. |
| **`ADR-07`: `Embeddings` المرنة** | `embedding_spaces(space_id, provider_id, model_id, dimensions, l2_normalized, status)` + `Zero-Downtime Reindexing` | **التصميم معتمد / اختيار النموذج وفرضية L2 `Deferred` للمرحلة 6** | فحص الأبعاد `dim` ومعيار الطول الإقليدي `‖v‖₂` الفعلي من استجابة API الحية قبل تثبيت قاعدة التطبيع اليدوي؛ وقياس أداء Android الفعلي (SQLite BLOB I/O + فك الترميز + الذاكرة). |
| **`ADR-08`: مزودو AI الأربعة** | `Adapters` مستقلة لـ `google_ai_studio`, `openrouter`, `groq`, `unorouter` + مفتاح مركّب `(provider_id, model_id)` | **البنية معتمدة / التحقق الحي `Deferred` للمرحلة 3** | **`Groq Whisper` و`UnoRouter` مصنّفان `UNVERIFIED`** لوضع المجاني الصارم حتى الإثبات الحي على حسابات مجانية بلا فواتير؛ والإفصاح الصريح عن مراجعة بيانات Google Free Tier في بوابة الموافقة 1. |
| **`ADR-09`: `OCR` والوسائط والـ `.aac`** | `.aac` في `DocumentStorageService` فقط (معتمد نهائيًا)؛ ومسار OCR الهجين (يشمل إبقاء `Tesseract` للمقارنة) | **`.aac` معتمد نهائيًا / اختيار OCR `Deferred` للمرحلة 5** | يُستثنى اختيار OCR تمامًا من المرحلة 1؛ ولا يُعتمد قبل قياس `CER/WER` على عينات عربية وإنجليزية. |
| **`ADR-10`: عزل `Interactive Quiz` عن `FSRS-5`** | نتائج الاختبارات مستقلة في `quiz_attempts` / `quiz_answers` | **معتمد نهائيًا** | تغذي توصيات `AI Study Assistant` فقط دون المساس بـ `FsrsStates` أو `ReviewLogs`. |

---

## 3. حدود المرحلة 1 الصارمة ومعايير القبول لكل صيغة (`Phase 1 Strict Scope`)

### ما يدخل في المرحلة 1 (`IN SCOPE ONLY`)
1. ترقية `AppDatabase` (`schemaVersion: 2 -> 3`) + تفعيل `PRAGMA journal_mode = WAL` + **التحقق التشغيلي الفعلي لـ `FTS5` و`WAL` على جهاز Android (`SM-S928B`)**.
2. إنشاء الجداول المحلية للمعرفة والتخزين وتتبع المصادر والموافقات (`documents`, `document_sections`, `document_chunks`, `document_unit_reports`, `flashcard_metadata`, `card_source_links`, `privacy_consents`) + تحديث `SyncDiagnosticsRepository.clearAllLocalData()`.
3. بناء `DocumentStorageService` (بحفظ الملفات الأصلية خارج SQLite، وحساب `SHA-256` لمنع التكرار، ودعم صيغة **`.aac`** ضمن `MP3/WAV/M4A/AAC/OGG` مع إبقاء `MediaStorageService` دون تغيير).
4. بناء `UnifiedExtractionPipeline` للاستخراج النصي والبنيوي المحلي فقط (`TXT/MD`, `CSV`, `XLSX`, `DOCX`, `PPTX+SpeakerNotes`, `Digital PDF`) داخل `Isolates` مع حفظ كامل المحتوى الأصلي وتطبيق **`Zero Silent Drop`** (`Total Units == Sum(Categorized Units)`).

### ما يُستثنى صراحة من المرحلة 1 (`EXPLICITLY OUT OF SCOPE`)
- **لا يوجد** اختيار أو دمج لمحركات `OCR` (مؤجل للمرحلة 5).
- **لا يوجد** ربط حي بمزودي الذكاء الاصطناعي أو مفاتيح API (مؤجل للمرحلة 3).
- **لا يوجد** اختيار لنموذج `Embeddings` أو بناء فهرس متجهات (مؤجل للمرحلة 6).
- **لا يوجد** بناء أو نشر لـ `Cloudflare Workers Gateway` (مؤجل للمرحلة 3).

### معايير القبول التفصيلية لكل صيغة في `Golden Corpus` (التفصيل الكامل في [`PHASE1_FINAL_ACCEPTANCE_CRITERIA.md`](file:///E:/Flashcard%20Quiz%20App/docs/architecture/phase0/PHASE1_FINAL_ACCEPTANCE_CRITERIA.md))

- **قاعدة عدم الإخفاء بالتجميع:** تُقاس العتبات أدناه **لكل ملف على حدة (`Per-File`) ولكل شريحة لغوية (عربي / إنجليزي / مختلط)**؛ ولا يجوز لمتوسط تجميعي إخفاء إخفاق أي ملف عربي أو إنجليزي أو مختلط.
- **فصل الأبعاد الأربعة:** (1) `Extraction Recall`، (2) `Structural Fidelity`، (3) `Zero Silent Drop` (حفظ الهوية والموقع والحالة وكود التحذير وإمكانية الاسترداد لكل وحدة غير مستخرجة)، (4) `Unsupported/Unrecoverable Content` (**لا يُعد التحذير أبدًا دليلًا على حفظ المحتوى**؛ ويُلزم الحفاظ على النص الأصلي كاملًا حيثما كان الاستخراج مدعومًا).

| الصيغة | معايير القبول الكمية الإلزامية (`Per-File & Per-Format Acceptance Criteria`) |
|---|---|
| **`TXT / Markdown`** | `>= 99.5%` استرجاع رمزي (`Extraction Recall`)، **`100%`** سلامة تدرج العناوين المتداخلة (`#..######`) وترتيب الفقرات (`Structural Fidelity`)، و**`0`** سقوط صامت. |
| **`CSV`** | **`100%`** تطابق عدد الصفوف والأعمدة، `>= 99.5%` تطابق قيم الخلايا (شاملًا الحقول متعددة الأسطر داخل اقتباس `""` والفواصل والترميز العربي UTF-8)، و**`0`** سقوط صامت. |
| **`XLSX`** | **`100%`** تطابق عدد وأسماء الأوراق (`Sheets`)، `>= 99.5%` استرجاع الخلايا غير الفارغة ومحاذاتها، واستخراج قيم الصيغ المخبأة (`Cached Formula Values`) أو نص الصيغة عند توفرها وتوثيق غياب القيمة المخبأة صراحة، و**`0`** سقوط صامت. |
| **`DOCX`** | `>= 99.0%` استرجاع رموز الفقرات والقوائم وخلايا الجداول (`Extraction Recall`)، `>= 99.0%` حفظ ترتيب القراءة (`LCS Order Score`)، **`100%`** حفظ مستويات العناوين المتداخلة، و**`0`** سقوط صامت. |
| **`PPTX`** | `>= 99.0%` استرجاع نصوص الشرائح، **`100%`** استخراج ملاحظات المحاضر (`ppt/notesSlides/*.xml`) حيثما وُجدت، **`100%`** دقة `slide_index` في `SourceLocator`، و**`0`** سقوط صامت. |
| **`Digital PDF`** | `>= 99.0%` استرجاع نص الصفحات الرقمية السليمة لكل ملف (عربي وإنجليزي ومختلط)، و**`100%` رصد وتوثيق صريح** في `document_unit_reports` + `warnings_json` لكل صفحة ممسوحة (`WARN_SCANNED_PAGE_NEEDS_OCR`) أو ذات ترميز عربي تالف (`WARN_ARABIC_FONT_GARBLE`) أو محمية/تالفة (`WARN_UNIT_ENCRYPTED_OR_CORRUPT`) دون أي حذف صامت. |

---

## 4. خارطة المراحل النهائية المحدّثة (`Phases 1–7`)

| المرحلة | النطاق المختصر | بوابة القبول الأساسية |
|---|---|---|
| **المرحلة 1** | `AppDatabase v3 + WAL` + التحقق الفعلي لـ `FTS5/WAL` على Android + `DocumentStorageService (.aac)` + `UnifiedExtractionPipeline` البنيوي المحلي فقط. | ترحيل `v2 -> v3` بـ `0%` فقدان + اجتياز معايير `Golden Corpus` لكل صيغة + `0` سقوط صامت + نجاح `FTS5/WAL` على Android فعليًا. |
| **المرحلة 2** | `ClassicalNlpProcessor` (12 خوارزمية بلا حذف محتوى قبل AI) + `ContentCoverageAnalyzer` + `LexicalSearchEngine` (`FTS5` + `DartBm25TableLexicalEngine`) + `AiJobManager`. | تطابق `FTS5` و`DartBm25` على Android وWindows + `0%` فقدان محتوى بالتقطيع + استئناف `AiJobManager` بـ `0` إعادة تنفيذ للخطوات المكتملة. |
| **المرحلة 3** | `Secure AI Gateway` (Cloudflare Workers + D1 + KV Cache) + تحقق حي للمزودين الأربعة (شاملًا إثبات مجانية `Groq` وتوثيق/إثبات `UnoRouter`) + `Play Integrity` (`PLAY_RECOGNIZED` + `MEETS_DEVICE_INTEGRITY`) + `Kotlin AndroidKeyStore MethodChannel` + `PrivacyConsentService` + `FreeModeGuard`. | اختبارات D1 الذرية والتزامن والسباق وميزانية الكتابة + بث SSE بلا أخطاء `1102` + `0` مفاتيح في APK + إثبات رفض أي انتقال لمدفوع + تقييم عملي لخطر بث الصوت الكبير. |
| **المرحلة 4** | `AI Flashcard Generator` (9 أنواع) + `AI QA` (Schema, Grounding, Dedupe, Contradiction) + مراجعة وتعديل الشرح وإعادة التوليد + الحفظ عبر `FlashcardRepository`. | رفض `100%` من حالات الهلوسة/المكرر/JSON المعطوب في الاختبار + بقاء البطاقات المعتمدة ومصادرها بعد حذف المستند. |
| **المرحلة 5** | مقارنة `OCR` الموثقة (`Tesseract` vs `ML Kit` vs `Gemini Vision` عربيًا وإنجليزيًا) + دمج `OCR` و`STT` (`.aac` وغيرها) وموافقة التصعيد. | نتائج `CER/WER` موثقة على عينات عربية وإنجليزية على Android + حفظ الطوابع الزمنية. |
| **المرحلة 6** | مقارنة `Embeddings` الحية + **فحص الأبعاد `dim` ومعيار الطول الإقليدي `‖v‖₂` الفعلي** + قياس أداء Android الفعلي (SQLite BLOB I/O + فك الترميز + الذاكرة) + `Hybrid RAG` + `AI Chat` + `AI Study Assistant` + توسعة `StatisticsRepository`. | نتائج `Recall@5 / MRR@10` موثقة + `Abstention Test` + `Zero-Downtime Reindexing` + تطابق تحليلات المساعد مع `ReviewLogs`. |
| **المرحلة 7** | `Interactive Quiz` (6 أنواع + اختبارات علاجية) + `AppShell` النهائي (بعد حسم وصول `Decks/Stats/Settings`) + اختبار E2E شامل على Android. | بقاء `FSRS-5` و`ReviewLogs` غير متأثرة + عمل `Flashcards/FSRS/Saved Quiz` 100% Offline + `flutter analyze = 0` + ثبات الأداء على Android. |

---

## 5. الشرط الوحيد لبدء المرحلة 1
- **تأكيد الموافقة الصريحة من المالك على بدء المرحلة 1** بالنطاق المحلي المحصور أعلاه (وفق [`PHASE1_FINAL_ACCEPTANCE_CRITERIA.md`](file:///E:/Flashcard%20Quiz%20App/docs/architecture/phase0/PHASE1_FINAL_ACCEPTANCE_CRITERIA.md)).
- *(ملاحظة صريحة: يبقى قرار نمط الوصول في الواجهة إلى `Decks` و`Statistics` و`Settings` داخل `AppShell` غير محسوم ومؤجلًا حتى مرحلة تنفيذ `AppShell`، ولا يعيق بدء المرحلة 1).*

---

## 6. تحديث الأدلة المنفّذة فعليًا — المرحلة 3 (`2026-12-06`)

- **Cloudflare Workers Gateway + D1 + KV (`gateway/`):** تم التنفيذ والتحقق التشغيلي داخل `workerd` مع D1 وKV فعليين (`10/10` اختبارات ناجحة؛ `tsc --noEmit`: `0` أخطاء):
  - **تحديثات D1 الذرية والتزامن:** `25` طلبًا متزامنًا على حد `5` طلبات -> قُبلت `5` بالضبط ورُفضت `20` بـ `429` مع **`0` تجاوز للحصة** و**`0` كتابات KV**.
  - **ميزانية كتابة D1:** `d1_writes = 2` في حالة الاستقرار لبث `SSE`.
  - **بث `SSE` والملفات الكبيرة:** بث `SSE` عربي/إنجليزي ناجح + تمرير تيار ثنائي بحجم `12 MB` عبر `ReadableStream` دون تخزين مؤقت في الذاكرة (`buffered_in_memory = false`). لم تُفعّل خطة Cloud Run البديلة لاجتياز Cloudflare جميع الاختبارات الإلزامية.
- **البنية التحتية للمزودين الأربعة و`STRICT_FREE`:** تم تنفيذ المحولات الأربعة المستقلة (`GoogleAiStudioAdapter`, `GroqAdapter`, `OpenRouterAdapter`, `UnoRouterAdapter`) بهوية مركبة `(provider_id, model_id)`. يبقى `UnoRouter` معطّلًا (`disabled`) و`Groq Whisper` غير متاح في `STRICT_FREE`، ويُرفض أي نموذج مدفوع أو غير موثّق التسعير أو منتهي المجانية.
- **أمن Android الفعلي (`SM-S928B` / `R5CWC4KJJ2F`، API `37`):** تم التحقق حيًا عبر `AttestationKeystoreChannel.kt`:
  - `key_security_level = "strongbox"` (`is_inside_secure_hardware = true`، `private_key_exportable = false`) عبر `KeyInfo.getSecurityLevel()`.
  - توقيع وتحقق `SHA256withECDSA` (`ecdsa_signature_verified = true`, `ecdsa_tampered_rejected = true`).
  - دمج `com.google.android.play:integrity:1.4.0` وتجربته حيًا مع Play Services (أعاد `-16 CLOUD_PROJECT_NUMBER_IS_INVALID` المتوقع على نسخة debug غير مربوطة بعد بـ Play Console)، مع التحقق من سياسة `PLAY_RECOGNIZED` + `MEETS_DEVICE_INTEGRITY` ورفض `MEETS_BASIC_INTEGRITY` وحدها في البوابة.
- **الخصوصية والموافقة والانحدار:** `PrivacyConsentService` يمنع الإرسال بـ `0` طلبات HTTP قبل الموافقة الصريحة وفور الإلغاء؛ `flutter analyze --no-pub`: `0` مشاكل؛ `flutter test --no-pub`: **`82/82` ناجح**؛ مسح APK (`319` عنصرًا): **`0` مفاتيح API**؛ بيانات المستخدم الفعلية محفوظة `100%` (`app_db_user_version = 4`, `WAL`, `0` مخالفات FK).
- **تقارير المرحلة 3 الكاملة:** محفوظة في [`docs/architecture/phase3/`](file:///E:/Flashcard%20Quiz%20App/docs/architecture/phase3/PHASE3_IMPLEMENTATION_REPORT.md).

---

## 7. تحديث الأدلة المنفّذة فعليًا — المرحلة 4 (`2026-12-06`)

- **`AI Flashcard Generator` (9 أنواع) + `FREE_ONLY_MODE`:** تنفيذ `ApprovedFreeModelCatalog` (النماذج السبعة المجانية المثبتة فقط؛ `0` نماذج مدفوعة و`0` نماذج Groq)، و`AiFlashcardGeneratorService` المار 100% عبر `SecureAiGatewayClient` مع فرض `PrivacyConsentService` قبل إنشاء أي مهمة أو اتصال شبكة.
- **`AI QA Pipeline` (4 بوابات):** تنفيذ التحقق من المخطط (`Schema`)، والتأصيل المصدري (`Grounding`)، وإزالة التكرار (`Deduplication`)، وكشف التناقض (`Contradiction`) مع رفض **`100%`** من حالات الهلوسة والتكرار والتناقض وJSON المعطوب في الاختبارات.
- **المراجعة والحفظ وبقاء البطاقات بعد حذف المستند:** تنفيذ شاشة المراجعة وتعديل الشرح وإعادة التوليد (`AiDraftReviewScreen`) والحفظ عبر `FlashcardRepository.createFlashcard(...)` الحالي دون أي تعديل على `FSRS-5`، مع إثبات بقاء البطاقات المعتمدة و`flashcard_metadata` و`card_source_links` (`documentTitleSnapshot`, `documentSha256Snapshot`, `sourceQuote`) بعد حذف المستند المصدري (`ON DELETE SET NULL`).
- **التحقق والانحدار:** `flutter analyze --no-pub`: `0` مشاكل؛ `flutter test --no-pub`: **`88 / 88` ناجح**؛ `gateway`: **`12 / 12` ناجح**.
- **تقارير المرحلة 4 الكاملة:** محفوظة في [`docs/architecture/phase4/`](file:///E:/Flashcard%20Quiz%20App/docs/architecture/phase4/PHASE4_IMPLEMENTATION_REPORT.md).

---

## 8. تحديث الأدلة المنفّذة فعليًا — المرحلة 5 (`2026-12-06`)

- **بوابة الوسائط المتعددة (`POST /v1/ai/multimodal`) ضمن `FREE_ONLY_MODE`:** تنفيذ دعم `image` (OCR) و`audio` (STT) حصريًا عبر النماذج المجانية المثبتة (`google_ai_studio:gemini-3.5-flash-lite`) مع حظر `groq:whisper-large-v3` وكل نموذج مدفوع (`403`) وفرض موافقة المستخدم وحصص D1 (`13/13` اختبار `workerd` ناجح).
- **`HybridOcrService` و`HybridSttService` (`mobile/lib/features/ocr_stt/`):**
  - مسار محلي Offline أولًا + تصعيد سحابي مشروط بالموافقة الصريحة (`cloudOcrProcessing`, `cloudSttProcessing`, `googleAiStudioFreeTierDisclosure`).
  - دعم الصور المائلة/منخفضة الجودة وPDF الممسوح متعدد الصفحات، وتقطيع الصوت الطويل (`.aac`/`.mp3`/`.wav`/`.m4a`/`.ogg`) مع الطوابع الزمنية `[start_ms, end_ms]` ورصد الضوضاء (`WARN_AUDIO_HIGH_NOISE`) دون أي سقوط صامت (`document_unit_reports`).
  - تكامل كامل عبر `OcrSttIngestionService` مع `LexicalSearchEngine` و`AiFlashcardGeneratorService` وبقاء بطاقات المراجعة والطوابع الزمنية بعد حذف الملف الصوتي، دون تعديل مستخرجات المرحلة 1 أو `FlashcardRepository` أو `FSRS-5`.
- **التحقق والانحدار:** `flutter analyze --no-pub`: `0` مشاكل؛ `flutter test --no-pub`: **`91 / 91` ناجح**؛ `gateway`: **`13 / 13` ناجح**.
- **تقارير المرحلة 5 الكاملة:** محفوظة في [`docs/architecture/phase5/`](file:///E:/Flashcard%20Quiz%20App/docs/architecture/phase5/PHASE5_IMPLEMENTATION_REPORT.md).

---

## 9. تحديث الأدلة المنفّذة فعليًا — المرحلة 6 (`2026-12-06`)

- **ترقية قاعدة البيانات (`AppDatabase v4 -> v5`):** إضافة `embedding_spaces` و`chunk_embeddings` (Float32 BLOB) و`chat_conversations` و`chat_messages` مع فهارسها وتحديث `clearAllLocalData()` دون أي تعديل على `FSRS-5` أو `FlashcardRepository` أو `AiFlashcardGeneratorService`.
- **بوابة `Embeddings` (`POST /v1/ai/embed`) ضمن `FREE_ONLY_MODE`:** قياس فعلي لـ `observed_dimensions` و`observed_l2_norms` (`‖v‖₂`) من الاستجابة الفعلية دون افتراض، وتطبيع شرطي فقط عند الحاجة (`Float32VectorCodec.normalizeIfNeeded`)، وحظر النماذج المدفوعة (`openai/text-embedding-3-large` -> `403`)، مع دعم `Zero-Downtime Reindexing` (`14/14` اختبار `workerd` ناجح).
- **`HybridRagEngine` و`AiChatRepository` و`AiStudyAssistantService`:** دمج `FTS5/BM25` + البحث الدلالي المتجهي المحلي + `RRF` وإعادة الترتيب المجانية الحتمية، مع بوابة تأصيل وامتناع (`Abstention`) ترفض الأسئلة غير المدعومة والمراجع المختلقة (`Recall@5` و`MRR@10 = 1.0`)، ومحادثات متعددة مقيدة بالمستندات وتنجو من إعادة تشغيل SQLite، ومساعد دراسة ذكي بالأوضاع الخمسة + قراءة فقط لإحصاءات `FSRS-5`.
- **التحقق والانحدار:** `flutter analyze --no-pub`: `0` مشاكل؛ `flutter test --no-pub`: **`93 / 93` ناجح**؛ `gateway`: **`14 / 14` ناجح**.
- **تقارير المرحلة 6 الكاملة:** محفوظة في [`docs/architecture/phase6/`](file:///E:/Flashcard%20Quiz%20App/docs/architecture/phase6/PHASE6_IMPLEMENTATION_REPORT.md).

---

## 10. تحديث الأدلة المنفّذة فعليًا — المرحلة 7 والاكتمال النهائي للمنصة (`2026-12-06`)

- **ترقية قاعدة البيانات (`AppDatabase v5 -> v6`):** إضافة جداول `interactive_quizzes` و`quiz_questions` و`quiz_attempts` مع فهرسين وتحديث `clearAllLocalData()` دون أي تعديل على `flashcards` أو `decks` أو `fsrs_states` أو `review_logs`.
- **محرك الاختبار التفاعلي (6 أنواع + Offline + علاجي + عزل `FSRS-5`):** تنفيذ `QuizQuestionType` (`mcq`, `true_false`, `fill_blank`, `matching`, `ordering`, `short_answer`) و`QuizGrader` (تصحيح حتمي Offline بالعربية والإنجليزية) و`InteractiveQuizRepository` (حفظ المحاولات محليًا، الاختبارات العلاجية من الأخطاء، توليد الاختبارات Offline من مستندات قاعدة المعرفة، وتحليلات الضعف للقراءة فقط) مع إثبات اختباري أن `fsrs_states` و`review_logs` لا تتأثران مطلقًا (`0` تعديلات).
- **هيكل التطبيق النهائي (`AppShell` ذو الأقسام الخمسة):** توحيد الملاحة في 5 أقسام رئيسية (`Flashcards`, `Generator`, `Assistant`, `Quiz`, `AI Chat`) مع الحفاظ على وصول بضغطة واحدة إلى `Study`, `Decks`, `Statistics`, `Settings` داخل `FlashcardsHubTab` دون حذف أو إخفاء أي ميزة قائمة، ومعالجة تجاوزات الشاشات الضيقة (`360x780`) في `study_home_tab.dart` و`settings_tab.dart` في وضعي LTR وRTL.
- **التحقق والانحدار وبناء Android APK:**
  - `flutter analyze --no-pub`: **`0` مشاكل**.
  - `flutter test --no-pub -j 1`: **`95 / 95` ناجح (`0` فشل)**.
  - `gateway`: `tsc --noEmit` (`0` أخطاء) و`vitest run` (**`14 / 14` ناجح**).
  - بناء Android Debug APK: **`flutter build apk --debug --no-pub` ناجح (`42.7s`)** إلى `mobile/build/app/outputs/flutter-apk/app-debug.apk`.
  - ملاحظة تشغيلية للتحقق الحي على الهاتف: أظهر `adb devices -l` الجهاز `R9PN70SFMPJ` بحالة `unauthorized` (بانتظار قبول نافذة USB Debugging على الهاتف أو إعادة توصيل `SM-S928B` / `R5CWC4KJJ2F` لتثبيت APK المرحلة 7 وتشغيل الفحص الحي).
- **تقارير المرحلة 7 الكاملة:** محفوظة في [`docs/architecture/phase7/`](file:///E:/Flashcard%20Quiz%20App/docs/architecture/phase7/PHASE7_IMPLEMENTATION_REPORT.md).

---

## 10. تحديث الأدلة المنفّذة فعليًا — المرحلة 7 النهائية (`2026-12-06`)

- **ترقية قاعدة البيانات (`AppDatabase v5 -> v6`):** إضافة الجداول الثلاثة `interactive_quizzes` و`quiz_questions` و`quiz_attempts` وفهرسيها (`idx_quiz_questions_quiz_id`, `idx_quiz_attempts_quiz_id`) وتحديث `clearAllLocalData()` دون أي تعديل على `FSRS-5` أو `review_logs` أو `FlashcardRepository`.
- **محرك الاختبارات التفاعلية (`Interactive Quiz` — 6 أنواع + Offline + اختبارات علاجية):**
  - دعم الأنواع الستة: `Multiple Choice (mcq)`، `True / False (true_false)`، `Fill in the Blank (fill_blank)`، `Matching (matching)`، `Ordering (ordering)`، `Short Answer (short_answer)`.
  - تصحيح حتمي محلي Offline ثنائي اللغة (`QuizGrader`)، مستويات صعوبة (`easy`/`medium`/`hard`)، مؤقت اختياري، شرح بعد الإجابة، حفظ محلي للمحاولات، إنشاء اختبار من مستندات قاعدة المعرفة (`generateOfflineQuizFromDocument`)، وإنشاء اختبار علاجي تلقائي للأسئلة الخاطئة فقط (`createRemediationQuizFromAttempt`).
  - **حماية `FSRS-5` المثبتة بالاختبار:** فصل كامل بين `quiz_attempts` و`review_logs`؛ صفر تعديل على `fsrs_states` أو `review_logs` عند تقديم المحاولات أو إنشاء الاختبارات العلاجية، مع قراءة ملخص الضعف (`getWeaknessSummary`) بشكل للقراءة فقط.
- **الواجهة النهائية ذات الأقسام الخمسة (`Final 5-Section AppShell`):**
  - الأقسام الخمسة الرئيسية: `Flashcards` (مع وصول بنقرة واحدة إلى `Study` و`Decks` و`Statistics` و`Settings` دون حذف أو إخفاء أي ميزة سابقة)، `Generator`، `Assistant`، `Quiz`، `AI Chat`.
  - دعم كامل للعربية (`RTL`) والإنجليزية (`LTR`) وإصلاح تجاوز الشاشات الضيقة (`360px`) في `study_home_tab.dart` و`settings_tab.dart` وتصيير التبويب النشط مباشرة.
- **التحقق والانحدار وبناء Android النهائي:**
  - `flutter analyze --no-pub`: **`0` مشاكل**.
  - `flutter test --no-pub -j 1`: **`95 / 95` ناجح (`0` فشل، `31s`)**.
  - `gateway`: `tsc --noEmit` (`0` أخطاء) و`vitest run` (**`14 / 14` ناجح**).
  - بناء حزمة Android Debug APK النهائية (`flutter build apk --debug --no-pub`): **نجح في `45.8s`** (`mobile/build/app/outputs/flutter-apk/app-debug.apk`).
  - حالة الجهاز الفعلي وقت البناء: الجهاز الموصول `R9PN70SFMPJ` كان في حالة `unauthorized` (بانتظار موافقة USB Debugging) وجهاز `SM-S928B` غير متصل حاليًا؛ تم توثيق أوامر التثبيت والتحقق الحي الجاهزة في تقرير Android E2E.
- **تقارير المرحلة 7 الكاملة:** محفوظة في [`docs/architecture/phase7/`](file:///E:/Flashcard%20Quiz%20App/docs/architecture/phase7/PHASE7_IMPLEMENTATION_REPORT.md).
