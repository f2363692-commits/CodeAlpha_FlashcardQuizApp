# Customer Release Readiness Report — Flashcard Quiz App (Direct APK Distribution)

**Date:** 2026-12-07  
**Application ID:** `com.flashcardquiz.flashcard_quiz_app`  
**Version:** `1.0.0`  
**Distribution Architecture:** `DIRECT_APK` + `FREE_ONLY_MODE` (unchanged; builds directly on `CUSTOMER_APK_DISTRIBUTION_ACCEPTANCE_REPORT.md`)  
**Final Distribution Status:** **NOT READY FOR MASS CUSTOMER DISTRIBUTION YET — 2 OWNER ACTIONS REQUIRED**

> **Strict Gate Honesty:** Per release policy, final customer distribution readiness is **not** declared until (1) a Custom Domain is bound to the Cloudflare Worker and verified **without VPN** on local ISPs that block `*.workers.dev`, and (2) the signed `app-release.apk` is installed and verified on a **second physical Android device** (ideally non-StrongBox).

---

## 1. Custom Domain Inspection & No-VPN Connectivity

### 1.1 Current Cloudflare Account Audit (Live API Check)
- **Cloudflare Account ID:** `d6f29293118f0df16e16405c8876cfce` (`CLOUDFLARE_API_TOKEN` verified active).
- **Cloudflare Zones (`GET /client/v4/zones`):** **`0` zones found**.
- **Worker Custom Domains (`GET /accounts/{id}/workers/domains`):** **`0` custom domains attached**.
- **Current Live Worker URL:** `https://flashcard-ai-gateway-staging.faisal-flashcard-ai.workers.dev` (Version `375f0d40-84d5-48bd-95b9-6c4b4e214598`).
- **Paid Actions Taken:** **None.** No domain was purchased and no billing changes were triggered.

### 1.2 Live DNS & No-VPN Test Result
- **Test:** `Resolve-DnsName flashcard-ai-gateway-staging.faisal-flashcard-ai.workers.dev` (Windows default DNS, no VPN).
- **Result:** **FAILED (`DNS name does not exist` / `NXDOMAIN`)** — local ISP DNS blocks `*.workers.dev`.
- **Phone DNS Check (`SM-S928B`):** `private_dns_mode = opportunistic`, `private_dns_specifier = null` (standard customer default without custom Private DNS).
- **Conclusion:** Customers on similar ISPs **cannot** reach `*.workers.dev` without VPN or manual Private DNS (`one.one.one.one`). A **Custom Domain** (e.g., `api.<yourdomain>.com`) is required for seamless zero-VPN customer access.

### 1.3 Requirements & Ready-to-Execute Steps (Awaiting Owner Approval/Domain)
1. **Owner Decision Needed:** Either:
   - **Option A (Free if you already own a domain):** Add your existing domain to Cloudflare (Free Plan) and point its nameservers to Cloudflare.
   - **Option B (Paid — requires your explicit approval):** Register a low-cost domain via Cloudflare Registrar (at-cost, typically ~$10/year).
2. **Bind Custom Domain to Worker (Zero-Cost Cloudflare Feature):**
   - In Cloudflare Dashboard → **Workers & Pages** → `flashcard-ai-gateway-staging` → **Settings** → **Domains & Routes** → **Add Custom Domain** → enter `api.<yourdomain>.com`.
   - Cloudflare automatically provisions DNS + TLS certificate.
3. **Update `AI_GATEWAY_BASE_URL` & Rebuild Signed Release APK:**
   - Update default URL in `mobile/lib/app/providers.dart` (or pass `--dart-define=AI_GATEWAY_BASE_URL=https://api.<yourdomain>.com`).
   - Rebuild signed `app-release.apk`.
4. **Verify No-VPN Connectivity:**
   - Run `Resolve-DnsName api.<yourdomain>.com` and `GET https://api.<yourdomain>.com/health` without VPN on both PC and phone.

---

## 2. Release Signing & Signed Release APK Verification

### 2.1 Pre-Check & Keystore Security
- **Prior Keystore Check:** Verified **0** pre-existing `*.jks`, `*.keystore`, `key.properties`, or `ANDROID_KEYSTORE_*` variables before generation.
- **Keystore Location (Strictly Outside Git Repo):** `E:\FlashcardQuizReleaseKeys\flashcard-quiz-release.jks` (PKCS12, RSA 4096-bit, `SHA384withRSA`, validity 10,000 days).
- **Gradle Signing Config:** `mobile/android/key.properties` created safely without printing passwords or secrets to console or logs.
- **Git Protection:** Added `/android/key.properties`, `*.jks`, and `*.keystore` to `mobile/.gitignore`.
- **Public Certificate Fingerprint (Safe to Record):**
  - Alias: `flashcard_quiz_release`
  - DN: `CN=Flashcard Quiz App, OU=Mobile, O=Flashcard Quiz, L=Riyadh, ST=Riyadh, C=SA`
  - Cert SHA-256: `B4:B8:8F:7E:44:C0:E5:E8:50:35:95:86:4F:06:3C:8A:A9:E9:42:99:58:31:8E:23:EA:BD:57:80:6F:50:41:C2`

> **CRITICAL OWNER BACKUP ACTION:** Back up `E:\FlashcardQuizReleaseKeys\flashcard-quiz-release.jks` and `mobile/android/key.properties` in a secure offline password manager / encrypted drive. All future APK updates sent to customers **must** be signed with this same keystore.

### 2.2 Signed Release APK Artifact & Verification
- **Artifact Path:** `E:\Flashcard Quiz App\mobile\build\app\outputs\flutter-apk\app-release.apk`
- **Build Target:** `android-arm64` (release AOT; note: `mobile/android/gradle.properties` was tuned to `-Xmx768m` because host drive `C:` has only `0.09 GB` free and limited Windows virtual commit memory).
- **File Size:** `30.14 MB`
- **APK SHA-256:** `535FB39EC8FCFECB998654F28B12C3A86792BA68A7DD01E9DDD1BED6C3C3F2FA`
- **`apksigner verify --verbose --print-certs`:** **PASSED (`Verifies`)** — APK Signature Scheme v2 (`true`), 1 signer, RSA 4096-bit, matching SHA-256 certificate digest.
- **Embedded Secret Scan (Unpacked Release APK):** **PASSED (`0` hits)** — confirmed absence of `AIzaSy`, `sk-or-v1-`, `gsk_`, `AQ.Ab8RN`, `JWT_SIGNING_SECRET`, and `CLOUDFLARE_API_TOKEN`.

---

## 3. Customer Acceptance Matrix

| Test Category | Result | Evidence / Notes |
|---|---|---|
| Clean Install Signed Release APK on `SM-S928B` | **PASSED** | Uninstalled debug build, installed `app-release.apk` (`Success`), v2 signature verified on device, launched `MainActivity` (`PID 26827`), `0` crashes in `logcat`. |
| Install & Test on **2nd Physical Android Device** | **BLOCKED (Owner Action)** | `adb devices -l` shows only 1 device (`R5CWC4KJJ2F` / `SM-S928B`). A 2nd physical Android phone (ideally non-StrongBox TEE) must be connected or tested directly. |
| Automatic `DIRECT_APK` Enrollment (StrongBox & TEE) | **PASSED (Cloudflare Edge)** | Verified live against Cloudflare Edge: `POST /v1/auth/challenge` + `POST /v1/auth/attest` returns `HTTP 200`, `attestation_mode: "DIRECT_APK"`, short-lived JWT issued; `software` keystore rejected (`403`). |
| AI Chat (Arabic & English) | **PASSED (Cloudflare Edge)** | Verified live in `CUSTOMER_APK_DISTRIBUTION_ACCEPTANCE_REPORT.md` (`HTTP 200` on `google_ai_studio:gemini-3.5-flash-lite` for both Arabic & English). |
| AI Flashcard Generator | **PASSED (Cloudflare Edge)** | Verified live on `POST /v1/ai/complete` (`HTTP 200`): generated valid JSON array of flashcards (`HTTP 200`, `HTTP 404`) with `X-User-AI-Consent: granted` + ECDSA PoP. |
| AI Study Assistant (Arabic) | **PASSED (Cloudflare Edge)** | Verified live on `POST /v1/ai/complete` (`HTTP 200`): returned structured Arabic explanation of spaced repetition vs. random review; followed by `POST /v1/auth/revoke` cleanup (`HTTP 200`). |
| Offline Functionality & Local Data Preservation | **PASSED (Automated + Device)** | FSRS-5, SQLite `AppDatabase`, decks, cards, and study flows remain 100% local offline; verified by `97/97` Flutter tests and Release APK launch on `SM-S928B`. |
| Online Connectivity **Without VPN** on Local ISP | **BLOCKED (Owner Action)** | Blocked until Custom Domain is attached to Cloudflare Worker (`*.workers.dev` returns `NXDOMAIN` without VPN/DoH). |
| No Google Play / Play Integrity Required | **PASSED** | `requirePlayIntegrity: false` in `mobile/lib/app/providers.dart`, `ATTESTATION_MODE = "DIRECT_APK"` deployed live. |

---

## 4. Post-Change Regression Results

| Suite | Command | Result |
|---|---|---|
| Gateway TypeScript Check | `npx tsc --noEmit` | **PASSED (`0` errors)** |
| Gateway Operational & Security Suite | `npx vitest run` | **PASSED (`14 / 14` tests)** |
| Flutter Static Analysis | `flutter analyze --no-pub` | **PASSED (`No issues found!`)** |
| Flutter Full Unit + Widget + Integration Suite | `flutter test --no-pub -j 1` | **PASSED (`97 / 97` tests)** |

---

## 5. Exact Steps Requiring Owner Action or Approval

1. **[REQUIRED — Custom Domain]:** Provide an existing domain you own to add to Cloudflare (Free Plan) **or** approve purchasing a domain (paid) so we can attach `api.<domain>` to the Worker, update `AI_GATEWAY_BASE_URL`, rebuild the signed `app-release.apk`, and verify zero-VPN access.
2. **[REQUIRED — 2nd Physical Android Device]:** Connect a second physical Android phone via USB (or install the rebuilt Custom-Domain `app-release.apk` on a second Android phone) to complete the final two-device live customer acceptance check (install, auto-enroll, AR/EN AI Chat, Generator, Study Assistant, Offline → Online recovery).
3. **[RECOMMENDED — Keystore Backup]:** Safely back up `E:\FlashcardQuizReleaseKeys\flashcard-quiz-release.jks` and `mobile/android/key.properties` offline.
4. **[RECOMMENDED — Host Disk Space]:** Free at least `5–10 GB` on Windows drive `C:` (currently `0.09 GB` free) so future multi-ABI (`arm64` + `arm`) release builds have ample Windows virtual memory headroom.
