# Security and Privacy Final Check
## Flashcard Quiz App — Release `1.2.0+3`

**Date:** 2026-12-08

---

## 1. Secret & Credential Hygiene

- **Static Secret Scan (`mobile/lib`, `gateway/src`, `mobile/android/app/build.gradle.kts`):**
  - Scanned via PowerShell `Select-String` for `AIza...`, `sk-...`, `gsk_...`, `ghp_...`, PEM private key headers, and literal `storePassword`/`keyPassword` assignments.
  - **Result:** `0` leaked secrets or hardcoded credentials. `build.gradle.kts` loads release keystore credentials strictly from untracked `mobile/android/key.properties`.
- **Automated Secret Audit Test:** `Phase 3 Static Secret-Leakage Audit zero provider API keys or private keys exist in mobile/lib or mobile/android/app/src` passed inside `phase3_privacy_and_gateway_client_test.dart`.

---

## 2. Policy & Architecture Controls Verified

| Control | Expected State | Verified Configuration |
|---|---|---|
| **Gateway Mode** | `FREE_ONLY_MODE` | [wrangler.toml](file:///E:/Flashcard%20Quiz%20App/gateway/wrangler.toml) line 9: `GATEWAY_MODE = "FREE_ONLY_MODE"`; [ai_flashcard_models.dart](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/ai_generator/domain/ai_flashcard_models.dart) pins 7 approved `$0` models. |
| **Distribution / Attestation Mode** | `DIRECT_APK` | [wrangler.toml](file:///E:/Flashcard%20Quiz%20App/gateway/wrangler.toml) line 10: `ATTESTATION_MODE = "DIRECT_APK"`; [providers.dart](file:///E:/Flashcard%20Quiz%20App/mobile/lib/app/providers.dart) line 122: `requirePlayIntegrity: false`. |
| **Production Gateway Endpoint** | `https://flashcardquiz.dpdns.org` | [providers.dart](file:///E:/Flashcard%20Quiz%20App/mobile/lib/app/providers.dart) line 110 default `AI_GATEWAY_BASE_URL = 'https://flashcardquiz.dpdns.org'`. |
| **Explicit Privacy Consent** | Required before any external AI transmission | Verified by `phase3_privacy_and_gateway_client_test.dart` (`0` HTTP calls when consent is absent or revoked). |
| **Per-Conversation Source Isolation** | No cross-chat or global doc leakage | Verified by `source_isolation_and_migration_v7_test.dart` and live `R5CWC4KJJ2F` inspection (`مصادر هذه الجلسة: 0`). |

---

## 3. APK Signing & Certificate Verification

- **Artifact:** `E:\Flashcard Quiz App\mobile\build\app\outputs\flutter-apk\app-release.apk`
- **APK Signature Scheme v2:** Verified (`Verifies`, 1 signer).
- **Certificate DN:** `CN=Flashcard Quiz App, OU=Mobile, O=Flashcard Quiz, L=Riyadh, ST=Riyadh, C=SA` (`RSA 4096-bit`)
- **Certificate SHA-256 Digest:** `b4b88f7e44c0e5e8503595864f063c8aa9e9429958318e23eabd57806f5041c2`
