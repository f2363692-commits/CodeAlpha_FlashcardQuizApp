# Live Device Test Evidence — SM-S928B (Release APK)

**Device:** Samsung Galaxy S24 Ultra (`SM-S928B`, ADB ID `R5CWC4KJJ2F`)  
**Build:** `com.flashcardquiz.flashcard_quiz_app` `v1.0.0` (Release APK, SHA-256 `13A7CCF6B9ECE2E7818DB42259AF7467DC11C4A777AA41374C2CBC1C8C477562`)  
**Network:** Wi-Fi `"FAISAL"`, `private_dns_mode=opportunistic`, **NO VPN**  
**Production Gateway:** `https://flashcardquiz.dpdns.org`

---

## A. AI Chat
- **Test ID:** `LIVE-A-01` (Arabic, English, Follow-Up, Restart Persistence)
- **Result:** **PASS**
- **Device & Build:** `SM-S928B` / `app-release.apk` v1.0.0 (installed `2026-12-07 06:37:45 AST`)
- **Timestamp:** `2026-12-07 06:45:26 – 06:46:42 AST`
- **Steps Executed:**
  1. Force-stopped and launched `com.flashcardquiz.flashcard_quiz_app/.MainActivity`.
  2. Opened `المحادثة` tab and entered `محادثة دراسية #1` (bound to 1 uploaded study document).
  3. Sent Arabic & English prompts (`لخصه` + `What is active recall in one sentence?`) and a multi-turn follow-up (`Give one short example of it`).
  4. Force-stopped app (`am force-stop`) and relaunched `MainActivity`, navigated back to `المحادثة`.
- **Actual Evidence:**
  - Arabic cloud reply rendered on screen: `"تطور الحوسبة مر عبر عصور مختلفة تبدأ بعصر الحواسيب المركزية (Mainframe) حيث يُشارك العديد من الأشخاص حاسوباً واحداً (1:N)، مروراً بالحواسيب الشخصية..."`
  - English follow-up reply rendered on screen: `"A short example of a ubiquitous computing application is Peer-to-Peer (P2P) games where client devices use sensors for physical integration..."`
  - Post-restart chat list preserved: `محادثة دراسية #1 — gemini-3.5-flash-lite • 1 مستندات`.
  - Production D1 `gateway_request_logs` recorded `POST /v1/ai/complete`, `google_ai_studio`, `gemini-3.5-flash-lite`, `FREE_ONLY_MODE`, `HTTP 200` (`444ms`, `621ms`).
- **Notes:** Zero VPN used; authentic StrongBox device JWT + ECDSA PoP.

---

## B. AI Study Assistant
- **Test ID:** `LIVE-B-01` (Explain Topic & Simplify Concept)
- **Result:** **PASS**
- **Device & Build:** `SM-S928B` / `app-release.apk` v1.0.0
- **Timestamp:** `2026-12-07 06:38:40 – 06:48:01 AST`
- **Steps Executed:**
  1. Opened `المساعد` tab (`المصادر المرفوعة: 1 مستندات`).
  2. Accepted explicit Privacy Consent dialog (`أوافق`) on first cloud request.
  3. Tested `شرح موضوع` (English & Arabic) and `تبسيط` (`Mainframe computing`), then triggered `سؤال من المادة` and `مقارنة`.
- **Actual Evidence:**
  - Arabic reply on screen: `"مرحباً! نعم، أستطيع التحدث وفهم اللغة العربية بشكل كامل. كيف يمكنني مساعدتك اليوم؟"` (RTL layout intact).
  - Grounded Simplify reply from uploaded doc: `"The mainframe era represents the first major trend in computing history. During this time, computers were scarce resources managed by experts behind closed doors..."`
  - Production D1 recorded `SM-S928B` enrollment (`99fa0cf6-d65e-417f-a167-b067549aa725`, `key_security_level=strongbox`, `DIRECT_APK_ENROLLED`) and `HTTP 200` (`621ms`).
- **Test ID:** `LIVE-B-02` (Summarize Section UI Mode)
- **Result:** **FAIL (UI Gap)**
- **Actual Evidence:** UI hierarchy dump of `AiStudyAssistantTab` confirmed exactly 4 mode chips (`شرح موضوع`, `تبسيط`, `سؤال من المادة`, `مقارنة`). No 5th `تلخيص قسم` chip is exposed in the UI, although `summarizeSection()` exists in `AiStudyAssistantService`.

---

## C. AI Flashcard Generator
- **Test ID:** `LIVE-C-01` (PDF/DOCX Import, Paste Text, Draft Edit/Reject/Approve/Save on Phone)
- **Result:** **NOT TESTED** (Interactive Phone UI) / **MOCK ONLY** (Automated Flutter E2E)
- **Device & Build:** `SM-S928B` / `app-release.apk` v1.0.0
- **Timestamp:** `2026-12-07 06:48:24 – 06:49:22 AST`
- **Notes / Limitations:** During ADB UI automation attempt (`task-3602`), the phone was actively in use by the owner (media/file browser foreground), so interactive SAF PDF/DOCX selection and draft review on the phone were not forced. Production Gateway `/v1/ai/complete` JSON flashcard generation passed live (`HTTP 200`), and `phase4_ai_generator_e2e_test.dart` passed (`MOCK ONLY`).

---

## D. OCR
- **Test ID:** `LIVE-D-01` (Arabic & English Image OCR + Low-Confidence Warning on Phone)
- **Result:** **NOT TESTED** (Live Phone) / **MOCK ONLY** (Automated `phase5_ocr_stt_and_benchmark_test.dart`)
- **Timestamp:** `2026-12-07 06:49:22 AST`
- **Notes / Limitations:** Requires manual gallery/camera selection of real Arabic & English images on `SM-S928B`.

---

## E. STT
- **Test ID:** `LIVE-E-01` (Arabic & English Microphone Recording + Timestamps on Phone)
- **Result:** **NOT TESTED** (Live Phone) / **MOCK ONLY** (Automated `phase5_ocr_stt_and_benchmark_test.dart`)
- **Timestamp:** `2026-12-07 06:49:22 AST`
- **Notes / Limitations:** Requires physical human speech into `SM-S928B` microphone; cannot be honestly executed via ADB alone.

---

## F. Interactive Quiz
- **Test ID:** `LIVE-F-01` (6 Question Types, Grading, FSRS/ReviewLogs Isolation on Phone)
- **Result:** **NOT TESTED** (Live Phone) / **MOCK ONLY** (Automated `phase7_quiz_and_appshell_test.dart`)
- **Timestamp:** `2026-12-07 06:49:22 AST`
- **Notes / Limitations:** All 6 question types, remediation, and strict FSRS-5/ReviewLogs isolation passed in automated tests (`MOCK ONLY`), but interactive phone walkthrough on `SM-S928B` was not executed while device was in owner use.
