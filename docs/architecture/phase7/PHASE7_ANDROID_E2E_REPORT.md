# Phase 7 — Android Build & Physical Device E2E Report

**Date:** 2026-12-06  
**Target Platform:** Android (`com.flashcardquiz.flashcard_quiz_app`)  
**Build Artifact:** [app-debug.apk](file:///E:/Flashcard%20Quiz%20App/mobile/build/app/outputs/flutter-apk/app-debug.apk) (`193,246,955` bytes / `184.3 MiB`, built `2026-12-06 22:33:13`)

---

## 1. Android APK Build Verification (Verified)

| Check | Command | Result |
|---|---|---|
| Static Analysis | `flutter analyze --no-pub` | **PASSED (`0` issues)** |
| Android Debug APK Build | `flutter build apk --debug --no-pub` | **PASSED (`42.7s`, exit code `0`)** |
| Native Android Security Layer | `AttestationKeystoreChannel.kt` + `com.google.android.play:integrity:1.4.0` | **Preserved & compiled cleanly** |
| Static Secret-Leakage Audit | `phase3_privacy_and_gateway_client_test.dart` | **PASSED (`0` API keys or private keys in `mobile/lib` or `mobile/android/app/src`)** |

---

## 2. Physical Device ADB Status (Direct Observation)

Command executed on `2026-12-06`:
```powershell
adb devices -l
```

Observed output:
```text
List of devices attached
R9PN70SFMPJ            unauthorized transport_id:1
```

### Status Summary
- **Currently Attached Device (`R9PN70SFMPJ`):** Connected over USB in **`unauthorized`** state (the Android "Allow USB debugging?" RSA authorization prompt has not yet been accepted on-screen).
- **Previously Verified Device (`SM-S928B` / `R5CWC4KJJ2F`, Android API `37`):** Not attached during this Phase 7 build window.
  - *Prior hardware-verified baseline on `SM-S928B` (`R5CWC4KJJ2F`)*: `key_security_level = "strongbox"`, `is_inside_secure_hardware = true`, `private_key_exportable = false`, `SHA256withECDSA` verified, SQLite `WAL` active, `0` FK violations, `FTS5` + `DartBm25TableLexicalEngine` parity verified, and user data preserved (`1` deck, `2` flashcards).
- **Honest Verification Boundary:** Because `R9PN70SFMPJ` is currently `unauthorized` and `SM-S928B` is disconnected, live `adb install -r` and live on-device `AppDatabase v6` probe execution for the newly built Phase 7 APK are **pending USB debugging authorization** (not fabricated or assumed).

---

## 3. Ready-to-Execute Live Verification Commands (Once Device Is Authorized)

Once USB debugging is accepted on `R9PN70SFMPJ` (or `SM-S928B` / `R5CWC4KJJ2F` is reconnected):

```powershell
# 1. Install the freshly built Phase 7 Debug APK (preserving existing user data)
adb install -r "E:\Flashcard Quiz App\mobile\build\app\outputs\flutter-apk\app-debug.apk"

# 2. Launch the app
adb shell am start -n com.flashcardquiz.flashcard_quiz_app/.MainActivity

# 3. Run the live Android probe (verifies app_db_user_version == 6, WAL, 0 FK violations, StrongBox Keystore, and user data preservation)
dart "E:\Flashcard Quiz App\scratch\phase3\call_android_phase3_probe.dart" <vm_service_ws_uri>
```
