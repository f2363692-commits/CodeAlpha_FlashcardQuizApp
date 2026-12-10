# Direct APK Distribution Guide
## Flashcard Quiz App — Version `1.2.0+3` (`DIRECT_APK`)

**Package ID:** `com.flashcardquiz.flashcard_quiz_app`  
**Version:** `1.2.0` (`versionCode: 3`)  
**Distribution Model:** Direct APK distribution (no Google Play Store / Google Play Console release)  
**Production AI Gateway:** `https://flashcardquiz.dpdns.org` (`FREE_ONLY_MODE` + `DIRECT_APK`)

---

## 1. APK Distribution & Installation

1. **Distribution Artifact:** Share [app-release.apk](file:///E:/Flashcard%20Quiz%20App/mobile/build/app/outputs/flutter-apk/app-release.apk) (`75,327,297` bytes / `71.8 MB`) via direct download link, local file transfer, or ADB.
2. **Android Requirements:**
   - **Minimum Android Version:** Android 7.0 (API Level `24`)
   - **Target SDK:** API Level `36`
   - **Architecture:** `arm64-v8a` / `armeabi-v7a` / `x86_64` (standard Flutter release APK)
   - **Permissions:** `INTERNET` (only when using online AI features or Cloud OCR/STT)
3. **Installing on User Devices:**
   - **Direct on Phone:** Open `app-release.apk` from the Android File Manager → allow *"Install unknown apps"* for the file manager/browser → tap **Install** (or **Update** if upgrading from `1.0.0` / `1.1.0`).
   - **Via ADB (for testing/local deployment):**
     ```powershell
     adb install -r "mobile/build/app/outputs/flutter-apk/app-release.apk"
     ```
     Using `-r` performs a non-destructive upgrade that preserves the user's SQLite database (`schemaVersion = 9`), flashcards, FSRS-5 review history, documents, and conversations.

---

## 2. Verifying APK Integrity & Signature Before Distribution

Always verify the APK checksum and v2 signature before sharing:

- **Expected File SHA-256:**
  `9F40D9141FEB48B411BD5BF7CF1C240DADE4E6908811870D7D542E0D74C1B99B`
  ```powershell
  Get-FileHash -Algorithm SHA256 "E:\Flashcard Quiz App\mobile\build\app\outputs\flutter-apk\app-release.apk"
  ```
- **Verify APK Signature (`apksigner`):**
  ```powershell
  apksigner verify --verbose --print-certs "E:\Flashcard Quiz App\mobile\build\app\outputs\flutter-apk\app-release.apk"
  ```
  Confirm:
  - `Verified using v2 scheme (APK Signature Scheme v2): true`
  - `Signer #1 certificate DN`: `CN=Flashcard Quiz App, OU=Mobile, O=Flashcard Quiz, L=Riyadh, ST=Riyadh, C=SA`
  - `Signer #1 certificate SHA-256 digest`: `b4b88f7e44c0e5e8503595864f063c8aa9e9429958318e23eabd57806f5041c2`

---

## 3. `DIRECT_APK` Device Registration & Network Requirements

- **How `DIRECT_APK` Registration Works:**
  Because this build is distributed outside Google Play (`ATTESTATION_MODE = "DIRECT_APK"` in [wrangler.toml](file:///E:/Flashcard%20Quiz%20App/gateway/wrangler.toml) and `requirePlayIntegrity: false` in [providers.dart](file:///E:/Flashcard%20Quiz%20App/mobile/lib/app/providers.dart)), the app uses `AttestationKeystoreChannel` (Android Keystore ECDSA Proof-of-Possession + per-install UUID) to obtain short-lived JWT sessions (`JWT_TTL_SECONDS = 900`) from `https://flashcardquiz.dpdns.org` without requiring Play Integrity tokens.
- **Offline vs. Online Features:**
  - **100% Offline (No Internet Required):** Deck & flashcard CRUD, FSRS-5 spaced repetition, linear study sessions, text/Office document extraction (`PDF` digital text, `DOCX`, `PPTX`, `XLSX`, `CSV`, `TXT`, `MD`), SQLite FTS5/BM25 lexical search, offline grounded flashcard generation, offline Interactive Quiz (all 6 question types, history, review, analytics), offline Study Assistant / Professor Mode fallback, and local JSON/ZIP backup & restore.
  - **Internet Required:** Cloud AI Flashcard generation, Cloud AI Chat / Professor Mode completions, Cloud embeddings, and Cloud Vision OCR / Audio STT via `FREE_ONLY_MODE` (all gated by explicit user consent).
- **Known Operational Limits:**
  - **PDF Scanned OCR Batch Cap:** `processPdfNeedsOcrPages` processes up to **24 `needs_ocr` pages per run** (`maxPagesPerRun = 24`) to protect device memory and free-tier quotas; PDFs with more than 24 scanned pages require tapping **Run OCR** (`تشغيل OCR`) again for remaining pages.
  - **Cloud OCR/STT Dependency:** On-device offline OCR/STT engines are not bundled (`_UnavailableLocalOcrEngine` / `_UnavailableLocalSttEngine`), so scanned PDFs, images, and audio rely on internet access to `FREE_ONLY_MODE` Gateway endpoints.
  - **Google Drive Cloud Backup:** Unit-tested for sign-in and error handling, but requires a live OAuth configuration & real-device Google account test before being relied on in production. Local JSON/ZIP backup works offline without OAuth.

---

## 4. Future App Updates & Keystore Safety

1. **Preserving the Same Signing Key:**
   Android refuses in-place upgrades (`adb install -r` or APK tap-to-update) if the signing certificate changes. **All future versions (`versionCode > 3`) MUST be signed with the exact same release keystore** (`SHA-256: b4b88f7e44c0e5e8503595864f063c8aa9e9429958318e23eabd57806f5041c2`).
2. **Backing Up Keystore Safely (Never in Git):**
   - `mobile/android/key.properties` and the `.jks` / `.keystore` file are excluded via `.gitignore` and must **never** be committed to Git or shared in docs.
   - Store an encrypted offline backup of both the keystore file and its credentials in a secure password manager / encrypted USB drive. Losing the keystore permanently prevents issuing in-place updates for installed users.
3. **Bumping Version Numbers:**
   Increment both `versionName` and `versionCode` in `mobile/pubspec.yaml` (e.g., `1.2.1+4`) before running `flutter build apk --release`.
