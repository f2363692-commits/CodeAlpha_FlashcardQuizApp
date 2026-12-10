# Final Release Build & APK Integrity Report — v1.1.0+2

**Project:** Flashcard Quiz App (`E:\Flashcard Quiz App`)  
**Build Timestamp:** 2026-12-08 04:22 AST (UTC+3)  
**Artifact Path:** `E:\Flashcard Quiz App\mobile\build\app\outputs\flutter-apk\app-release.apk`  
**Build Status:** **SUCCEEDED & VERIFIED (Pending User Review Before Device Install / Live Tests)**

---

## 1. Pre-Build Verification Gates

1. **Versioning Updated (`mobile/pubspec.yaml`):**
   - `versionName`: `1.1.0`
   - `versionCode`: `2` (`version: 1.1.0+2`)
2. **Database Schema & Migration Paths (`mobile/lib/core/database/app_database.dart`):**
   - `schemaVersion => 9` verified across chained `onUpgrade` paths (`from < 2`, `from < 3`, `from < 4`, `from < 5`, `from < 6`, `from < 7`, `from < 8`, `from < 9`).
   - Verified `v2 → v9`, `v6 → v9`, `v7 → v9`, and `v8 → v9` migration integrity (`PRAGMA integrity_check = ok`, `PRAGMA foreign_key_check = empty`), preserving `FSRS-5`, flashcards, quiz attempts, and chat sessions.
3. **Production Configuration Preserved:**
   - `AI_GATEWAY_BASE_URL`: `https://flashcardquiz.dpdns.org` (`mobile/lib/app/providers.dart` + explicit `--dart-define` during build)
   - `ATTESTATION_MODE`: `DIRECT_APK` (`requirePlayIntegrity: false`, `gateway/wrangler.toml`)
   - `GATEWAY_MODE`: `FREE_ONLY_MODE` (`ENVIRONMENT = "production"`)
4. **Automated Code & Test Gates (Executed After Version Update):**
   - `flutter analyze --no-pub`: **PASSED (`No issues found! (ran in 23.4s)`)**
   - `flutter test --no-pub -j 1`: **PASSED (`113 / 113` All tests passed! `0` failures, `0` skipped)**
   - Gateway `npx tsc --noEmit`: **PASSED (`0` errors)**
   - Gateway `npx vitest run`: **PASSED (`15 / 15` tests passed)**
5. **Source Secret Scan:**
   - Scanned `mobile/lib/**`, `pubspec.yaml`, `build.gradle.kts`, `gateway/wrangler.toml`, and `gateway/src/**`: **`0` embedded secrets or staging URLs** (only pattern redaction regexes in `unified_error_handler.ts`).

---

## 2. Signed Release APK Build Output

- **Build Command:**
  ```powershell
  flutter build apk --release --no-pub --dart-define=AI_GATEWAY_BASE_URL=https://flashcardquiz.dpdns.org
  ```
- **Gradle Outcome:** `BUILD SUCCESSFUL` (`assembleRelease`, `92.8s`)
- **Output Path:** `E:\Flashcard Quiz App\mobile\build\app\outputs\flutter-apk\app-release.apk`
- **File Size:** `74,196,685` bytes (`70.76 MB`)
- **APK SHA-256:** `A9685301B01A81CB26731F4BC65F58B2E9E3ED7923B2DB91C1CD87B3E3D715A0`

---

## 3. APK Signature, Certificate & Manifest Verification

### A. Signing Certificate Verification (`apksigner verify --verbose --print-certs`)
- **Tool:** `E:\Android\Sdk\build-tools\36.1.0-rc1\apksigner.bat`
- **Result:** **`Verifies`**
- **APK Signature Scheme v1 / v2 / v3:** `v1 = false`, **`v2 = true`**, `v3 = false`
- **Number of Signers:** `1`
- **Signer #1 Certificate DN:** `CN=Flashcard Quiz App, OU=Mobile, O=Flashcard Quiz, L=Riyadh, ST=Riyadh, C=SA`
- **Signer #1 Key Algorithm & Size:** `RSA`, `4096` bits
- **Certificate SHA-256 Digest:** `b4b88f7e44c0e5e8503595864f063c8aa9e9429958318e23eabd57806f5041c2` (**100% exact match with Release `1.0.0+1` certificate**)
- **Certificate SHA-1 Digest:** `921fc873248a85433178965ed8cf77ed23a08be1`
- **Public Key SHA-256 Digest:** `de5c6caafe8f83f16fc2be9b956878b57c736eecb2bfe26d2b3a4e413a13e0b7`

### B. Package Metadata & Installability (`aapt2 dump badging`)
- **Package Name:** `com.flashcardquiz.flashcard_quiz_app`
- **Version Code:** `2`
- **Version Name:** `1.1.0`
- **Min SDK:** `24` (`mobile/android/app/build.gradle.kts`)
- **Compile SDK:** `35`
- **Target SDK:** `36`
- **Native ABIs:** `'arm64-v8a'`, `'armeabi-v7a'`, `'x86_64'`
- **Declared Permissions:** `android.permission.INTERNET`, `com.flashcardquiz.flashcard_quiz_app.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`

### C. APK Content, URL & Secret Scan
- **Production Gateway (`https://flashcardquiz.dpdns.org`):** **Present in `libapp.so`**
- **Staging/Localhost Gateway (`workers.dev`, `trycloudflare`, `ngrok`, `:8787`):** **`0` hits**
- **Keystore / Key / Env Files (`*.jks`, `*.keystore`, `*.env`, `key.properties`):** **`0` files packaged** (only Android Gradle & Google Play Services Maven `.properties` metadata present)
- **Embedded Secret Patterns (`AIzaSy`, `sk-or-v1-`, `gsk_`, `AQ.Ab8RN`, `JWT_SIGNING_SECRET`, `CLOUDFLARE_API_TOKEN` across `assets/`, `res/`, `libapp.so`, `classes*.dex`):** **`0` hits**

---

## 4. Stop-Rule Compliance

- **APK NOT installed** on any physical device (`adb install` not run).
- **Phone database Migration NOT executed** on live user data.
- **Live device acceptance tests NOT started** — awaiting owner review of this report.
