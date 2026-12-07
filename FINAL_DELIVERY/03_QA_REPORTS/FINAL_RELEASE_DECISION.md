# Final Release Decision

## Selected Decision: **NOT READY FOR RELEASE** *(specifically: Not Ready for Google Play Production Distribution; Ready at Source/Debug Level Pending Release Keystore & Final Unlocked Device Sign-Off)*

*(Per Section 12 classification options: **NOT READY FOR RELEASE** is selected conservatively and accurately rather than over-claiming production readiness while production signing & hardware E2E checks remain blocked.)*

## Evidence Supporting This Decision
1. **Production Release Signing (`BLOCKED — RELEASE KEY REQUIRED`):** After auditing `mobile/android/app/build.gradle.kts` and removing the unsafe `signingConfigs.getByName("debug")` fallback on `release`, both `flutter build appbundle --release --no-pub` and `flutter build apk --release --no-pub` correctly halted because no production Android keystore is configured on this host (`BLK-001`). Without a signed `app-release.aab` / `app-release.apk`, Play Store / production distribution cannot proceed.
2. **Quality & Remediation Verified at Codebase Level (`PASS`):**
   - `flutter analyze --no-pub`: `No issues found!` (`0` errors/warnings).
   - `flutter test --no-pub --reporter expanded`: `45 / 45` unit & widget tests passing (`FND-001` through `FND-007`, `FND-009`, `FND-010` covered).
   - Security & Data Integrity audit passed (`PRAGMA foreign_keys = ON`, transactions, ZIP traversal rejection, SHA-256 checksum verification, zero secrets in source, minimal manifest permissions).
   - Physical `SM-S928B` `--profile` telemetry verified `Canvas::saveLayer` dropped `65.25%` (`1600 -> 556`) and verified `Home` + `Statistics` Arabic RTL Dark UI live via screenshot.
3. **Open Hardware/Cloud Sign-Off Items (`NOT VERIFIED`):**
   - Full unlocked-device `.mp3` SAF audio playback E2E, full manual interactive E2E across all 4 Theme/Language visual modes, and Release APK install remain open due to device lockscreen timeout (`BLK-002`).
   - Live Google Drive AppData OAuth 2.0 Sign-In/Backup/Restore remains `NOT VERIFIED — OAUTH CONFIGURATION REQUIRED` pending Cloud Console Android SHA-1 OAuth client registration (`BLK-003`).

## Minimum Steps to Transition to `READY FOR PRODUCTION RELEASE`
1. Provision maintainer's private Android keystore via untracked `mobile/android/key.properties` and execute `flutter build appbundle --release --no-pub` + `flutter build apk --release --no-pub` + `apksigner verify`.
2. Register both Debug and Release SHA-1 certificates in Google Cloud Console (Drive API enabled, `drive.appdata` scope).
3. Unlock Samsung `SM-S928B` (`R5CWC4KJJ2F`), install `app-release.apk`, run the unlocked Audio `.mp3` SAF playback checklist, local Backup/Restore, Google Drive live backup/restore, and inspect Light/Dark + EN/AR screenshots.
