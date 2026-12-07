# Phase 3 Android Security Verification Report

- **Date:** `2026-12-06`
- **Physical Device Verified:** Samsung Galaxy S24 Ultra (`SM-S928B`, ADB serial `R5CWC4KJJ2F`, Android API `37`)
- **Application ID:** `com.flashcardquiz.flashcard_quiz_app`
- **Native Bridge:** `AttestationKeystoreChannel.kt` (`MethodChannel`: `com.flashcardquiz.flashcard_quiz_app/attestation_keystore`)

---

## 1. Runtime Hardware Keystore Verification (`SM-S928B` Live Evidence)

Executed live via `ext.flashcard.verifyPhase3AndroidSecurity` on `SM-S928B`:

| Security Property | Observed Live Runtime Value | Status |
| --- | --- | --- |
| Keystore Provider | `AndroidKeyStore` | **VERIFIED** |
| Key Algorithm & Curve | `EC` (`secp256r1` / P-256), `key_size = 256` | **VERIFIED** |
| Runtime `KeyInfo.getSecurityLevel()` (API `>= 31`) | **`strongbox`** (`KeyProperties.SECURITY_LEVEL_STRONGBOX`) | **VERIFIED ON HARDWARE** |
| `isInsideSecureHardware` | **`true`** | **VERIFIED ON HARDWARE** |
| `privateKeyExportable` (`privateKey.encoded != null`) | **`false`** (private key material non-exportable) | **VERIFIED ON HARDWARE** |
| `SHA256withECDSA` Live Signing (`ecdsa_signature_length`) | `96` chars Base64 DER | **VERIFIED ON HARDWARE** |
| Valid Payload Signature Verification | `ecdsa_signature_verified = true` | **VERIFIED ON HARDWARE** |
| Tampered Payload Rejection | `ecdsa_tampered_rejected = true` | **VERIFIED ON HARDWARE** |
| API `24–30` Fallback Compatibility | Implemented via `KeyInfo.isInsideSecureHardware` (`tee` vs `software`) | **IMPLEMENTED** |

---

## 2. Google Play Integrity Verification

1. **Android Client SDK (`com.google.android.play:integrity:1.4.0`):**
   - Compiled into `app-debug.apk` and invoked live on `SM-S928B` via `IntegrityManagerFactory.create(context).requestIntegrityToken(...)`.
   - Observed live Play Services response: `play_integrity_invoked = true`, `play_integrity_ok = false`, `play_integrity_error_code = -16` (`CLOUD_PROJECT_NUMBER_IS_INVALID`).
   - **Honest Interpretation:** This confirms the official Play Integrity SDK is wired and communicating with Google Play Services on the physical device. Issuance of signed `PLAY_RECOGNIZED` tokens requires linking the release package to a Google Cloud Project in Google Play Console before production release.
2. **Gateway Server-Side Verdict Enforcement (`gateway/src/security/play_integrity.ts`):**
   - Verified in `workerd` (`gateway_operational.test.ts` Test 3):
     - `PLAY_RECOGNIZED` + `MEETS_DEVICE_INTEGRITY` + `strongbox`/`tee` -> **ACCEPTED (`200`)** -> issues short-lived JWT (`900s`).
     - `MEETS_BASIC_INTEGRITY` alone -> **REJECTED (`403 PLAY_INTEGRITY_BASIC_ONLY_REJECTED`)**.
     - `UNRECOGNIZED_VERSION` -> **REJECTED (`403 PLAY_INTEGRITY_APP_UNRECOGNIZED`)**.
     - Package name mismatch / expired timestamp / nonce replay -> **REJECTED (`401`/`403`)**.
     - `software` key security level -> **REJECTED (`403 KEYSTORE_HARDWARE_BACKING_REQUIRED`)**.

---

## 3. Zero-Secret-in-APK Verification

- Static source scan (`mobile/lib/`, `mobile/android/app/src/`): **`0` matches**.
- Built APK scan (`app-debug.apk`, `319` non-media entries): **`0` API keys**; `0` private keys (1 benign MIME-rule XML entry in Apache Tika `tika-mimetypes.xml`).
