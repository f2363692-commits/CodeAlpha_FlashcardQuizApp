# Flashcard Quiz App

**CodeAlpha App Development Internship — Task 1**

An offline-first flashcard study app built with **Flutter**, **Riverpod** and **SQLite (Drift)**, in Arabic (RTL) and English (LTR).

| CodeAlpha requirement | Where it lives in the app |
| --- | --- |
| Question on the front, answer on the back, with a "Show Answer" button | Study session screen (`Show Answer` / `Hide Answer`) |
| Navigate with "Next" and "Previous" | Study session screen |
| Add, edit and delete flashcards | Study tab: the add button and each card's menu |
| Simple, clean UI | Material 3, light and dark themes |

Beyond the brief: decks, FSRS-5 spaced repetition, study statistics, local search, media cards, backup, and optional AI study tools that need a network connection.

```bash
cd mobile
flutter pub get
flutter run
```

The full documentation below is in Arabic.

---

تطبيق بطاقات تعليمية ذكي يعمل وفق مبدأ **Offline-First** باستخدام **Flutter + SQLite/Drift + Riverpod + FSRS-5**، ومتكامل مع بوابة ذكاء اصطناعي آمنة على **Cloudflare Workers (`FREE_ONLY_MODE`)** لتوفير المحادثة الدراسية ومساعد الدراسة وتوليد البطاقات واستخراج النصوص والنسخ الاحتياطي، دون تخزين أي مفاتيح API داخل تطبيق الهاتف.

---

## الميزات الأساسية السبعة

1. **إدارة البطاقات التعليمية (`flashcards`):** إنشاء البطاقات وتعديلها والبحث فيها وتصفيتها وحذفها، مع إظهار/إخفاء الإجابة (`Show Answer` / `Hide Answer`)، والتنقل الخطي (`Previous` / `Next`)، وتوليد البطاقات ومراجعتها عبر الاختبار التفاعلي.
2. **تنظيم المجموعات (`decks`):** إنشاء وتعديل وحذف مجموعات ملوّنة للبطاقات، مع نقل البطاقات بأمان إلى فئة غير المصنّفة (`Uncategorized`) عند حذف المجموعة (`onDelete: KeyAction.setNull`).
3. **التكرار المتباعد FSRS-5 (`spaced_repetition`):** تطبيق محرك `Fsrs5Engine` (`fsrs-5` / `default-w19-v5`) لحساب الصعوبة والاستقرار ومواعيد المراجعة وسجلات `review_logs`، إلى جانب `AI Chat` و`AI Study Assistant` بعزل مصادر لكل محادثة.
4. **الإحصائيات (`statistics`):** عرض مؤشرات الأداء الفعلية (إجمالي البطاقات، المجموعات، الجديدة، المستحقة اليوم، المتأخرة)، ومخطط نشاط الدراسة لـ 14 يومًا عبر `fl_chart`، وتوزيع التقييمات الأربعة (`Again / Hard / Good / Easy`).
5. **الوسائط المحلية والمعالجة متعددة الوسائط (`media`, `ocr_stt`, `extraction`):** دعم الصور (`.jpg`, `.jpeg`, `.png`, `.webp` حتى `5 MB`) والصوت (`.mp3`, `.m4a`, `.wav`, `.ogg` حتى `15 MB`، ودعم `.aac` في مسار STT) مخزّنة محليًا مع التحقق من البصمة السحرية (`Magic Bytes`) و`SHA-256` ومعالجة OCR/STT.
6. **النسخ الاحتياطي والاستعادة (`backup`):** التصدير والاستيراد بصيغ `JSON` (`schema_version: 1.0.0`) وحزم `ZIP` المتضمنة للوسائط مع التحقق المسبق الذري، ودعم النسخ الاحتياطي الاختياري عبر Google Drive (`drive.appdata`).
7. **التدويل والمظهر والحركة (`localization`, `theme`, `motion`):** دعم كامل للعربية (`RTL`) والإنجليزية (`LTR`) عبر `gen-l10n`، والوضع الفاتح والداكن (`Light` / `Dark` / `System`)، وعناصر تفاعلية تراعي تفضيلات تقليل الحركة وإمكانية الوصول.

---

## التقنيات المستخدمة

- **تطبيق الهاتف (`mobile/`):**
  - Flutter & Dart (`sdk: ^3.11.5`)
  - إدارة الحالة: `flutter_riverpod`
  - قاعدة البيانات المحلية: `drift` + `sqlite3` / `sqlite3_flutter_libs` (إصدار المخطط `schemaVersion = 7` مع هجرات متدرجة حتى `v6 -> v7` لعزل مصادر المحادثات)
  - الرسوم البيانية والوسائط والنسخ الاحتياطي: `fl_chart`, `audioplayers`, `image_picker`, `file_picker`, `archive`, `google_sign_in`, `googleapis`
- **البوابة السحابية (`gateway/`):**
  - Cloudflare Workers (`TypeScript`, `wrangler`)
  - Cloudflare D1 (`DB`) وCloudflare KV (`CACHE`)
  - الاختبارات: `vitest` مع `@cloudflare/vitest-pool-workers`

---

## معمارية التطبيق

- **Offline-First Core (`mobile/lib/core` & `mobile/lib/features`):** تعمل البطاقات والمجموعات ومحرك `FSRS-5` والإحصائيات والبحث المحلي (`FTS5` والمتجهات المحلية `HybridRagEngine`) والوسائط والنسخ الاحتياطي محليًا بالكامل على الجهاز.
- **Conversation Source Isolation:** لكل محادثة أو جلسة دراسية نطاق مستندات مستقل عبر جدول `conversation_documents` لمنع تسرّب المصادر بين المحادثات.
- **Secure AI Gateway (`gateway/src`):** وسيط خادمي على Cloudflare Workers يتولى التحقق من الجهاز (`Play Integrity` / `DIRECT_APK` مع توقيع `ECDSA PoP` وأرقام الجلسة `JWT`)، وإدارة الحصص اليومية في `D1`، والاتصال بمزودي النماذج دون كشف أي مفاتيح API للعميل.

---

## هيكل المستودع

- `mobile/` — كود تطبيق Flutter وموارد Android والاختبارات.
- `gateway/` — كود Cloudflare Worker Gateway وهجرات `D1` والاختبارات.
- `docs/` — وثائق التحليل والمعمارية وتقارير التدقيق والقبول الآمنة.
- `FINAL_DELIVERY/`, `FINAL_REMEDIATION_REPORTS/`, `FULL_SERVICES_AUDIT/` — تقارير التسليم والتدقيق المرجعية.
- `.gitignore` — قواعد استبعاد الملفات الحساسة والأسرار وملفات البناء والكاش وقواعد البيانات المحلية.
- `README.md` — دليل المشروع والتشغيل والاختبار والبناء.

---

## طريقة إعداد Flutter

```bash
cd mobile
flutter pub get
flutter gen-l10n
dart run build_runner build --delete-conflicting-outputs
```

---

## طريقة تشغيل التطبيق

لتشغيل التطبيق مع عنوان البوابة الإنتاجي أو عنوان بوابة محلي:

```bash
cd mobile
flutter run --dart-define=AI_GATEWAY_BASE_URL=https://flashcardquiz.dpdns.org
```

*(يعمل التطبيق بدون اتصال إنترنت للبطاقات وFSRS-5 والإحصائيات والوسائط حتى عند عدم الاتصال بالبوابة.)*

---

## طريقة إعداد Cloudflare Gateway

```bash
cd gateway
npm install
npm run d1:migrate:local
npm run dev
```

وللنشر على بيئة Cloudflare الخاصة بك بعد تهيئة `wrangler login` والتحقق من إعدادات [wrangler.toml](gateway/wrangler.toml):

```bash
cd gateway
npx wrangler d1 migrations apply flashcard_ai_gateway_db --remote
npx wrangler deploy
```

---

## إعداد أسرار Gateway محليًا (دون كشف قيمها)

لا تُحفظ أي مفاتيح API أو أسرار توقيع داخل Git أو تطبيق Flutter. لإعداد الأسرار في بيئة Cloudflare المشفّرة:

1. استخدم السكربت التفاعلي [setup-cloudflare-secrets.ps1](gateway/scripts/setup-cloudflare-secrets.ps1) أو أمر `npx wrangler secret put <SECRET_NAME>` مباشرة:
   - `JWT_SIGNING_SECRET`
   - `GOOGLE_AI_STUDIO_API_KEY`
   - `OPENROUTER_API_KEY`
   - `UNOROUTER_API_KEY`
   - `GROQ_API_KEY`
   - `PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON` (اختياري لوضع Play Integrity السحابي)
2. للتطوير المحلي مع `wrangler dev --local`، أنشئ ملف `.dev.vars` داخل `gateway/` محليًا (مستبعد تلقائيًا في `.gitignore`) ولا ترفعه إلى المستودع مطلقًا.

---

## أوامر الاختبارات

### اختبارات تطبيق Flutter
```bash
cd mobile
flutter analyze
flutter test
```

### اختبارات البوابة السحابية
```bash
cd gateway
npm run typecheck
npm test
```

---

## طريقة بناء APK

يتطلب بناء نسخة `Release` الموقّعة تهيئة مفتاح التوقيع محليًا خارج Git:

1. انسخ [key.properties.example](mobile/android/key.properties.example) إلى `mobile/android/key.properties` (مستبعد بـ `.gitignore`) وأدخل بيانات المستودع والمفتاح، **أو** صدّر متغيرات البيئة التالية:
   - `ANDROID_KEYSTORE_PATH`
   - `ANDROID_KEYSTORE_PASSWORD`
   - `ANDROID_KEY_ALIAS`
   - `ANDROID_KEY_PASSWORD`
2. نفّذ أمر البناء:

```bash
cd mobile
flutter build apk --release --dart-define=AI_GATEWAY_BASE_URL=https://flashcardquiz.dpdns.org
```

*(تمنع إعدادات Gradle في [build.gradle.kts](mobile/android/app/build.gradle.kts) توقيع نسخة Release بمفتاح Debug تلقائيًا.)*

---

## متطلبات Android

- **`minSdk`:** `24` (Android 7.0 فأحدث)
- **`compileSdk` / `targetSdk`:** وفق إعدادات Flutter الحالية (`flutter.compileSdkVersion` / `flutter.targetSdkVersion`)
- **Java / Kotlin Toolchain:** `JavaVersion.VERSION_17`
- **الأذونات الأساسية:** `android.permission.INTERNET` في [AndroidManifest.xml](mobile/android/app/src/main/AndroidManifest.xml) بالإضافة إلى `com.google.android.play:integrity:1.4.0`

---

## وضع التشغيل المجاني (`FREE_ONLY_MODE`)

يعمل هذا المشروع وبوابته السحابية وفق سياسة **`FREE_ONLY_MODE`** الصارمة:
- يفرض ملف [wrangler.toml](gateway/wrangler.toml) القيمة `GATEWAY_MODE = "FREE_ONLY_MODE"`.
- يتحقق [free_only_guard.ts](gateway/src/providers/free_only_guard.ts) قبل إرسال أي طلب إلى المزودين من أن النموذج متصل ومفعّل ومجاني بالكامل (`$0` للإدخال والإخراج والصوت، دون أسعار ثابتة أو بيانات تسعير مجهولة أو منتهية الصلاحية).
- تُرفض جميع النماذج المدفوعة أو غير المثبتة مجانيتها خادميًا برموز رفض صريحة (`403`)، ولا يُسمح بالتحويل الصامت إلى أي نموذج مدفوع.
