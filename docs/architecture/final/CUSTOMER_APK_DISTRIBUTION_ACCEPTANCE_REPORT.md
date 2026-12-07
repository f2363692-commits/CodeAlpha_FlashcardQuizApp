# Customer APK Distribution Acceptance Report (Direct APK — No Google Play)

**Date:** 2026-12-07  
**Deployed Gateway URL:** `https://flashcard-ai-gateway-staging.faisal-flashcard-ai.workers.dev` (Version ID: `375f0d40-84d5-48bd-95b9-6c4b4e214598`)  
**Attestation Mode:** `DIRECT_APK` (Hardware-Backed `AndroidKeyStore` StrongBox & TEE ECDSA P-256 + Single-Use Challenge Nonce + Short-Lived JWT + Per-Request ECDSA PoP + Device Revocation)  
**Policy Mode:** `FREE_ONLY_MODE`  
**Raw Live Cloud Evidence:** [direct_apk_live_acceptance_output.txt](file:///E:/Flashcard%20Quiz%20App/scratch/cloud/direct_apk_live_acceptance_output.txt)

---

## 1. Architecture Summary (Customer-Ready Direct APK)

- **Zero Google Play / Zero Play Integrity Requirement:** Both the Cloudflare Gateway (`ATTESTATION_MODE = "DIRECT_APK"`) and Flutter client (`requirePlayIntegrity: false` in [providers.dart](file:///E:/Flashcard%20Quiz%20App/mobile/lib/app/providers.dart)) enroll any customer Android phone automatically without Google Play Services or Play Integrity.
- **Zero Customer Technical Setup:** Customers do not need a Cloudflare account, API key, ADB, or manual authentication.
- **Hardware-Backed Key Security (StrongBox + Standard TEE):**
  - [AttestationKeystoreChannel.kt](file:///E:/Flashcard%20Quiz%20App/mobile/android/app/src/main/kotlin/com/flashcardquiz/flashcard_quiz_app/AttestationKeystoreChannel.kt) creates a non-exportable EC P-256 keypair in StrongBox when available and transparently falls back to standard hardware TEE `AndroidKeyStore` on devices without StrongBox.
  - Gateway rejects `software` and `unknown` keystores (`HTTP 403 KEYSTORE_HARDWARE_BACKING_REQUIRED`).
- **Anti-Abuse & Per-Device Isolation:**
  - Single-use D1 challenge nonce (atomic consume; replay returns `HTTP 401 INVALID_OR_EXPIRED_CHALLENGE`).
  - Per-install hardware key binding (`HTTP 403 INSTALL_KEY_MISMATCH` blocks hijacking an existing `install_id`).
  - Authenticated device revocation (`POST /v1/auth/revoke`) immediately blocks subsequent requests (`HTTP 401 INSTALL_NOT_REGISTERED_OR_REVOKED`) and forces a new keypair for re-enrollment.
  - Atomic D1 per-device quotas (`200 req/day`, `250,000 tokens/day`, `20 req/min`) + `FREE_ONLY_MODE` (`FreeOnlyGuard`).

---

## 2. Live Cloudflare Edge Acceptance Results (`12 / 12` PASSED)

Executed live against `https://flashcard-ai-gateway-staging.faisal-flashcard-ai.workers.dev` on `2026-12-07`:

| # | Test Case | Expected | Actual Live Result | Status |
|---|---|---|---|---|
| 1 | StrongBox customer device auto-enrollment | `200`, JWT issued | `HTTP 200`, `attestation_mode: "DIRECT_APK"`, `key_security_level: "strongbox"` | **PASS** |
| 2 | Nonce replay attack | `401` | `HTTP 401 INVALID_OR_EXPIRED_CHALLENGE` | **PASS** |
| 3 | Standard TEE (non-StrongBox) device enrollment | `200`, JWT issued | `HTTP 200`, `attestation_mode: "DIRECT_APK"`, `key_security_level: "tee"` | **PASS** |
| 4 | Software-only keystore device | `403` | `HTTP 403 KEYSTORE_HARDWARE_BACKING_REQUIRED` | **PASS** |
| 5 | Invalid ECDSA P-256 signature | `401` | `HTTP 401 ATTESTATION_KEY_SIGNATURE_INVALID` | **PASS** |
| 6 | Install ID key-hijack attempt | `403` | `HTTP 403 INSTALL_KEY_MISMATCH` | **PASS** |
| 7 | **Live Arabic AI Chat** (`google_ai_studio:gemini-3.5-flash-lite`) | `200`, real Arabic answer | `HTTP 200`: `"الذكاء الاصطناعي هو محاكاة الأنظمة الحاسوبية للقدرات والعمليات الذهنية البشرية مثل التعلم والاستنتاج واتخاذ القرار."` (`requestsUsed: 1/200`) | **PASS** |
| 8 | **Live English AI Chat** (`google_ai_studio:gemini-3.5-flash-lite`) | `200`, real English answer | `HTTP 200`: `"A SQL primary key is a column (or set of columns) that uniquely identifies each row in a table, ensuring no duplicate or null values are allowed."` (`requestsUsed: 2/200`) | **PASS** |
| 9 | Paid model rejection (`openrouter:openai/gpt-4o`) | `400`/`403` | `HTTP 400 MODEL_NOT_REGISTERED` | **PASS** |
| 10 | Groq unverified model rejection (`groq:llama-3.3-70b-versatile`) | `403` | `HTTP 403 MODEL_UNVERIFIED` | **PASS** |
| 11 | Authenticated device revocation (`POST /v1/auth/revoke`) | `200`, `revoked: true` | `HTTP 200 {"revoked":true}` | **PASS** |
| 12 | Post-revocation inference attempt | `401`/`403` | `HTTP 401 INSTALL_NOT_REGISTERED_OR_REVOKED` | **PASS** |

---

## 3. Regression & Physical Device Status

- **Gateway Suite:** `npx tsc --noEmit` (`0` errors) + `npx vitest run` (**`14 / 14` PASSED**).
- **Flutter Suite:** `flutter analyze --no-pub` (`0` issues) + `flutter test --no-pub -j 1` (**`97 / 97` PASSED**).
- **Physical Device #1 (`SM-S928B` / `R5CWC4KJJ2F`):** StrongBox ECDSA P-256 verified, `AppDatabase v6` WAL/FK verified, offline Arabic RAG & chat persistence verified, updated Direct-APK build installed & launched.

---

## 4. Honest Remaining Owner Items Before Public Customer Distribution

1. **Custom Domain on Cloudflare (Critical for Regions Blocking `*.workers.dev`):**
   - Local ISP DNS in the owner's region was empirically proven (`nslookup workers.dev 1.1.1.1`) to return spoofed `NXDOMAIN` for the entire `*.workers.dev` TLD.
   - **Action:** Attach a standard custom domain (e.g., `api.yourdomain.com`) to `flashcard-ai-gateway-staging` in Cloudflare Dashboard so customers connect with **zero VPN and zero DNS configuration**.
2. **Signed Production Release APK (`key.properties`):**
   - `flutter build apk --release` enforces the signing guard until the owner creates `E:\Flashcard Quiz App\mobile\android\key.properties` (pointing to their `.jks` release keystore) and passes `--dart-define=AI_GATEWAY_BASE_URL=https://<your-custom-domain>`.
3. **Second Physical Non-StrongBox Android Device:**
   - Only `SM-S928B` (`R5CWC4KJJ2F`) is currently connected via ADB; standard TEE enrollment was verified live against Cloudflare Edge (`cust-tee-*`) and should be smoke-tested on a second physical phone once available.
