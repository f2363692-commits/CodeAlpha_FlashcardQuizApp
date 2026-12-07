# Phase 3 Gateway Security Audit

- **Date:** `2026-12-06`
- **Audited Components:** `gateway/src/**`, `gateway/migrations/0001_phase3_gateway_schema.sql`, `mobile/lib/features/ai_gateway/**`, `mobile/android/app/src/main/kotlin/**`, compiled `app-debug.apk`.

---

## 1. Threat Model & Implemented Controls

| Security Domain | Control Implemented | Verification Evidence |
| --- | --- | --- |
| **App-to-Gateway Auth** | Challenge-response (`POST /v1/auth/challenge`) -> single-use nonce bound to `install_id` + `public_key_sha256` (120s TTL) -> `POST /v1/auth/attest` -> short-lived `HS256` JWT (`JWT_TTL_SECONDS=900`, capped at `<= 1800s`). | `gateway_operational.test.ts` Tests 3 & 4 (`PASS`). |
| **Proof-of-Possession (PoP)** | Every authenticated request requires `x-pop-signature`, `x-pop-timestamp` (`<= 120s` skew), `x-pop-nonce` signed via `SHA256withECDSA` over `METHOD\nPATH\nTIMESTAMP\nNONCE\nSHA256(BODY)`. Supports both Android ASN.1 DER and Web Crypto P1363 signatures. | `crypto.ts` + `gateway_operational.test.ts` Tests 4 & 7 (`PASS`). |
| **Play Integrity Policy** | Requires `requestPackageName == com.flashcardquiz.flashcard_quiz_app`, exact nonce match, timestamp `<= 120s`, `appRecognitionVerdict == PLAY_RECOGNIZED`, and `deviceRecognitionVerdict` containing `MEETS_DEVICE_INTEGRITY` (or `MEETS_STRONG_INTEGRITY`). **Explicitly rejects `MEETS_BASIC_INTEGRITY` alone (`403 PLAY_INTEGRITY_BASIC_ONLY_REJECTED`).** | `play_integrity.ts` + `gateway_operational.test.ts` Test 3 (`PASS`). |
| **Hardware Keystore Policy** | Rejects `software` / `unknown` key security levels (`403 KEYSTORE_HARDWARE_BACKING_REQUIRED`) unless explicitly overridden in staging; verified `strongbox` live on `SM-S928B`. | `gateway_operational.test.ts` Test 3 + physical `SM-S928B` probe (`PASS`). |
| **Untrusted Client Inputs** | Gateway ignores client-supplied `token_count`, `pricing`, `free_eligible`, and `providerIdentity`; computes server-side token estimates and reconciles against actual upstream usage. | `gateway_operational.test.ts` Test 10 (`PASS`). |
| **Secret Isolation & Redaction** | Provider API keys are server-side Wrangler environment secrets only. `UnifiedErrorHandler.redactSecrets()` strips `AIza...`, `gsk_...`, `sk-or-v1-...`, and `Bearer ...` patterns before returning errors. | `gateway_operational.test.ts` Test 9 (`PASS`). |
| **Correlation & Audit Trail** | Every request receives `x-correlation-id`, structured JSON operational logs, and a persistent row in D1 `gateway_request_logs`. | `index.ts` + `gateway_operational.test.ts` Test 7 (`PASS`). |

---

## 2. Static Source & Binary APK Secret-Leakage Audit

1. **Static Source Scan (`phase3_privacy_and_gateway_client_test.dart`):**
   - Scanned all `.dart`, `.kt`, `.xml`, and `.json` files under `mobile/lib/` and `mobile/android/app/src/` for `AIza...`, `gsk_...`, `sk-or-v1-...`, and `-----BEGIN (EC |RSA )?PRIVATE KEY-----`.
   - **Result:** **`0` matches (`PASS`)**.
2. **Compiled Android APK Binary Scan (`mobile/build/app/outputs/flutter-apk/app-debug.apk`):**
   - APK size: `192,915,235` bytes; `319` non-media archive entries scanned (`classes*.dex`, `AndroidManifest.xml`, `assets/`, resources).
   - **Provider API Keys Found:** **`0`**.
   - **Private Key Pattern Note:** `1` benign false positive in `org/apache/tika/mime/tika-mimetypes.xml` (Apache Tika MIME-detection rule matching `.pem` file headers from a transitive dependency — contains no key material).

---

## 3. Remaining Production-Deployment Prerequisites (Not Defects)

- Live remote Cloudflare account deployment (`wrangler secret put JWT_SIGNING_SECRET`, provider secrets, and `PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON`) will occur only when the owner provisions production Cloudflare and Google Play Console credentials.
- Linking the production Google Cloud Project number to Google Play Console is required before `requestPlayIntegrityToken()` returns signed `PLAY_RECOGNIZED` tokens on Play Store builds.
