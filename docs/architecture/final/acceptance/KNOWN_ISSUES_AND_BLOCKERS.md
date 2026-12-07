# Known Issues, Findings & Blockers (Audit Read-Only)

**Audit Date:** 2026-12-07 (AST)  
**Policy:** Per Audit Rule 10, all findings below are documented with root cause and impact; **no code or D1 modifications were made** without owner approval.

---

## 1. Documented Findings (Require Owner Approval Before Fixing)

| ID | Severity | Finding | Root Cause | Impact |
|---|---|---|---|---|
| **ISS-01** | Medium (UI Gap) | `Summarize Section` mode is not exposed as a chip in `AiStudyAssistantTab` | `AiStudyAssistantTab` defines 4 `_AssistantMode` chips (`explain`, `simplify`, `answer`, `compare`), whereas `summarizeSection()` exists only in `AiStudyAssistantService`. | Users cannot trigger `Summarize Section` directly from the Study Assistant chip bar without typing a summarize prompt manually. |
| **ISS-02** | Low (Data Hygiene) | Legacy synthetic test rows remain in Production D1 `installs` table (`cust-strongbox-*`, `cust-tee-*`, revoked `prod-verify-*`) | Earlier pre-production cleanup SQL filtered only `rel-accept-%`, `direct-apk-%`, `test-%` and did not include `cust-%`. | Cosmetic/audit hygiene only; none of the revoked or synthetic rows hold active user data or affect live device quotas (`SM-S928B` has its own `99fa0cf6-d65e-417f-a167-b067549aa725`). |
| **ISS-03** | Low (Catalog Clarity) | `/v1/models` returns 3 Groq entries in catalog metadata alongside Google AI Studio & OpenRouter | Static catalog lists Groq entries with unverified pricing; `FreeOnlyGuard` blocks them at runtime (`403 MODEL_UNVERIFIED`). | Zero financial risk (cannot execute), but filtering unverified entries from `/v1/models` output would make the public catalog cleaner. |
| **ISS-04** | Low (Ops Naming) | Cloudflare Worker internal script name is still `flashcard-ai-gateway-staging` | Kept to preserve all 5 encrypted secrets and `flashcardquiz.dpdns.org` Custom Domain binding without re-uploading plaintext keys. | Invisible to customers; runtime `ENVIRONMENT` is confirmed `"production"`. |
| **ISS-05** | Low (Build Host) | Windows build host drive `C:` has only `0.09 GB` free | Host disk pressure required `mobile/android/gradle.properties` `-Xmx768m` and `android-arm64`-only release build. | Current APK covers `arm64-v8a` (virtually all modern Android phones); legacy 32-bit `armeabi-v7a` devices would need a multi-ABI build after freeing `C:` space. |

---

## 2. Unexecuted Live-Device Tests Preventing `ACCEPTED FOR RELEASE`

1. **Test C (Interactive PDF/DOCX Import + Draft Edit/Reject/Approve/Save on `SM-S928B`)** — `NOT TESTED` interactively on phone UI (requires manual SAF file selection while phone is idle).
2. **Test D (Live Arabic & English Image OCR + Low-Confidence Warning on `SM-S928B`)** — `NOT TESTED` interactively on phone UI.
3. **Test E (Live Arabic & English Microphone STT + Timestamps on `SM-S928B`)** — `NOT TESTED` (requires physical human speech into microphone).
4. **Test F (Live 6-Type Interactive Quiz Walkthrough on `SM-S928B`)** — `NOT TESTED` interactively on phone UI.
5. **Test G (Live Airplane-Mode / Wi-Fi-Off FSRS-5 Review & Stats Walkthrough on `SM-S928B`)** — `NOT TESTED` live (avoided cutting Wi-Fi while owner was actively using the phone).
6. **2nd Physical Android Device (Non-StrongBox TEE)** — `BLOCKED` (only 1 physical device `SM-S928B` connected via USB).
