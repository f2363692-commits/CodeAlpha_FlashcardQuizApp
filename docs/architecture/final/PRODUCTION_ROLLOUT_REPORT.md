# Production Rollout & Live Verification Report — Flashcard Quiz App

**Date:** 2026-12-07  
**Production Gateway URL:** `https://flashcardquiz.dpdns.org`  
**Worker Version ID:** `6fd3d841-454e-4b36-bed1-aa2496edc328`  
**Application ID:** `com.flashcardquiz.flashcard_quiz_app` (`1.0.0`)  
**Release APK SHA-256:** `13A7CCF6B9ECE2E7818DB42259AF7467DC11C4A777AA41374C2CBC1C8C477562`  
**Signing Certificate SHA-256:** `b4b88f7e44c0e5e8503595864f063c8aa9e9429958318e23eabd57806f5041c2` (unchanged approved keystore)

---

## أ) ما نُشر فعليًا (Deployed to Production)

1. **Cloudflare Resources Audited Before Deployment:**
   - **D1 Database:** `flashcard_ai_gateway_db` (`e0f6ad0e-22cb-4c43-a74f-5d2840e2589c`) — single database in account; synthetic staging test rows (`attestation_challenges`, `rel-accept-*`, `direct-apk-*`, `test-*`) cleaned before rollout.
   - **KV Namespace:** `CACHE` (`09d42a196a354eb38b15c6725699eaa4`) — verified bound.
   - **Encrypted Worker Secrets (5/5 present, zero values exposed):** `GOOGLE_AI_STUDIO_API_KEY`, `OPENROUTER_API_KEY`, `UNOROUTER_API_KEY`, `GROQ_API_KEY`, `JWT_SIGNING_SECRET`.
   - **Custom Domain:** `flashcardquiz.dpdns.org` (`enabled: true`, TLS active, `ssl_verify=0`).
   - *Note on Cloudflare Worker Service Name:* The Cloudflare Worker script name remains `flashcard-ai-gateway-staging` (single free-tier Worker preserving all encrypted secrets and the Custom Domain binding), while its runtime environment is now **`ENVIRONMENT = "production"`**.

2. **Production Gateway Configuration & Security Gates:**
   - `ENVIRONMENT = "production"`
   - `GATEWAY_MODE = "FREE_ONLY_MODE"`
   - `ATTESTATION_MODE = "DIRECT_APK"`
   - `ALLOW_SOFTWARE_KEYSTORE_IN_STAGING = "false"`
   - **Live Verification on `https://flashcardquiz.dpdns.org` (Normal DNS, No VPN):**
     - `GET /health` → **`HTTP 200`**, `environment: "production"`, `mode: "FREE_ONLY_MODE"`.
     - `GET /v1/models` → **`HTTP 200`**, `16` enabled free models, **`0` paid models**.
     - `POST /v1/staging/verify-providers` → **`HTTP 404 NOT_FOUND`** (blocked in Production).
     - `POST /v1/staging/stream-passthrough-probe` → **`HTTP 404 NOT_FOUND`** (blocked in Production).
     - `POST /v1/ai/complete` (`google_ai_studio:gemini-3.5-flash-lite`) → **`HTTP 200`** (free Arabic completion).
     - `POST /v1/ai/complete` (`openrouter:openai/gpt-4o`) → **`HTTP 400 MODEL_NOT_REGISTERED`** (zero paid fallback).
     - `POST /v1/ai/embed` (`google_ai_studio:gemini-embedding-001`) → **`HTTP 200`**, `dim=3072`.

3. **Flutter Production Build & Post-Change Regression:**
   - Updated `AI_GATEWAY_BASE_URL` default in `mobile/lib/app/providers.dart` to `https://flashcardquiz.dpdns.org`.
   - Fixed missing Privacy Consent prompt in `AiStudyAssistantTab` and `AiChatConversationScreen` (previously `PrivacyConsentService` blocked first-time cloud requests before any network call and `catch (_)` showed a misleading "unreachable" error).
   - Gateway `tsc --noEmit`: **`0` errors**; `vitest run`: **`14 / 14` passed**.
   - `flutter analyze --no-pub`: **`No issues found!`**.
   - `flutter test --no-pub -j 1`: **`97 / 97` passed** (includes FSRS-5, SQLite migration, AI Generator E2E, OCR/STT, Embeddings/Hybrid RAG, Quiz, and UI widgets).
   - Rebuilt signed Release APK (`mobile/build/app/outputs/flutter-apk/app-release.apk`, `30.14 MB`) using the **existing approved keystore** (`apksigner verify`: `Verifies`, v2 scheme `true`), confirmed embedded URL `https://flashcardquiz.dpdns.org` only, and **`0` embedded secrets**.

---

## ب) ما اختُبر على الهاتف فعليًا (`SM-S928B` — دون VPN)

- **Network State on `SM-S928B`:** Wi-Fi `"FAISAL"`, `private_dns_mode = opportunistic`, **NO VPN active**.
- **In-Place Signed Release Update:** `adb install -r app-release.apk` → **`Success`** (same release certificate).
- **Phone-to-Gateway Health Check:** `curl https://flashcardquiz.dpdns.org/health` from `SM-S928B` → **`HTTP 200`** (`dns=0.11s`, `tls=0.42s`, `total=0.57s`, `ssl_verify=0`).
- **Automatic Hardware-Backed Device Enrollment (`DIRECT_APK`):** Verified live in Cloudflare D1 — `SM-S928B` automatically enrolled with:
  - `install_id`: `99fa0cf6-d65e-417f-a167-b067549aa725`
  - `key_security_level`: **`strongbox`**
  - `app_recognition_verdict`: **`DIRECT_APK_ENROLLED`**
- **Play Integrity:** **Intentionally NOT executed** in `DIRECT_APK` mode (`requirePlayIntegrity: false`, per the owner's direct-APK non-Google-Play architecture).
- **Live Study Assistant (English & Arabic) on `SM-S928B` UI:**
  - Privacy Consent dialog shown and accepted (`أوافق`).
  - Real cloud replies rendered on screen in both English and Arabic (`"مرحباً! نعم، أستطيع التحدث وفهم اللغة العربية بشكل كامل. كيف يمكنني مساعدتك اليوم؟"`), logged in D1 as `POST /v1/ai/complete`, `google_ai_studio:gemini-3.5-flash-lite`, **`HTTP 200`**, `latency_ms: 621`.
- **AI Chat / Generator / OCR / STT / Embeddings Status (Honest Separation):**
  - **AI Flashcard Generator & Embeddings:** Verified live against the Production Gateway API (`/v1/ai/complete` and `/v1/ai/embed` `dim=3072`, `HTTP 200`) and via `97/97` Flutter E2E integration tests; interactive file-upload / audio-recording UI flows on `SM-S928B` (Generator document upload, camera/gallery OCR, microphone STT) were **not** manually driven via ADB during this run and should be spot-checked interactively by the owner on the phone.

---

## ج) ما لا يزال يحتاج إجراءً يدويًا من مالك الحساب

1. **اختبار تفاعلي سريع للميزات التي تتطلب ملفات/صوت على `SM-S928B`:** تجربة رفع ملف أو لصق نص في **المولّد**، وتجربة صورة في **OCR** وملف صوتي في **STT** و**المحادثة الذكية** مباشرةً من شاشة الهاتف.
2. **اختبار التثبيت على جهاز Android ثانٍ (غير StrongBox إن أمكن):** لإتمام التحقق الميداني على جهازين مختلفين قبل التوزيع الواسع للعملاء.
3. **النسخ الاحتياطي لمفتاح التوقيع:** حفظ نسخة احتياطية آمنة خارجيًا من `E:\FlashcardQuizReleaseKeys\flashcard-quiz-release.jks` و`mobile/android/key.properties`.
4. **ملاحظة اختيارية حول اسم الـ Worker في Cloudflare:** الخدمة تعمل حاليًا ببيئة `ENVIRONMENT = "production"` على `https://flashcardquiz.dpdns.org` وبكل الأسرار المشفرة، مع بقاء اسم السكربت الداخلي `flashcard-ai-gateway-staging` (غير مرئي للمستخدمين). إعادة تسميته إلى اسم منفصل تتطلب إعادة رفع الأسرار الخمسة يدويًا — غير ضروري للتشغيل الحالي.
5. **مساحة القرص `C:` (موصى به):** تفريغ `5–10 GB` على القرص `C:` لتسهيل بناء حزم متعددة المعماريات (`arm64` + `arm`) مستقبلًا.
