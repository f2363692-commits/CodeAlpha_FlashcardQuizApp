# Final Release Validation Report

## 1. Android Release Configuration Audit
- **Application ID / Namespace:** `com.flashcardquiz.flashcard_quiz_app`
- **Version:** `versionName: "1.0.0"`, `versionCode: 1` (from `mobile/android/local.properties` + `flutter.versionName`/`versionCode`)
- **SDK Compatibility:** `minSdk: 24`, `targetSdk: 36`, `compileSdk: flutter.compileSdkVersion` (`36` in `FlutterExtension.kt`; `aapt2 dump badging` on debug build reports `compileSdkVersion='35'` / `'Baklava'`, `targetSdkVersion:'36'`), Java/Kotlin `17`
- **Flutter SDK:** `3.41.7` (stable) / Dart `3.11.5`
- **Permissions (`AndroidManifest.xml`):** `android.permission.INTERNET` only (+ Android generated `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`)
- **App Label & Icon:** `Flashcard Quiz`, `@mipmap/ic_launcher` (`mdpi` through `xxxhdpi`)
- **Build Configuration (`mobile/android/app/build.gradle.kts`):**
  - Shader asset bundled via `pubspec.yaml`: `shaders/metaball_glass.frag`.
  - `isMinifyEnabled = false`, `isShrinkResources = false` preserved deliberately to prevent stripping Drift/SQLite/JNI/`googleapis` reflection classes without full R8 verification.

## 2. Signing Configuration Audit & Remediation
- **Initial State Found:** `buildTypes.release` previously specified `signingConfig = signingConfigs.getByName("debug")`. Pre-edit copy preserved at `FINAL_DELIVERY/04_EVIDENCE/build_logs/build.gradle.kts.pre_release.bak`.
- **Remediation Applied:**
  - Updated `mobile/android/app/build.gradle.kts` to read signing credentials strictly from untracked `mobile/android/key.properties` or environment variables (`ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`), with zero fallback to debug signing.
  - Added Gradle `taskGraph.whenReady` guard blocking any `*Release` task unless valid release signing properties & keystore exist.
  - Verified `mobile/android/.gitignore` ignores `key.properties`, `**/*.keystore`, and `**/*.jks`.
  - Added safe template `mobile/android/key.properties.example` without secrets.

## 3. Release Build & Artifact Verification Results
- **`flutter pub get --offline`:** Passed (`exit 0`).
- **`flutter analyze --no-pub`:** Passed (`No issues found!`, `8.6s`, archived in `04_EVIDENCE/build_logs/flutter_analyze.txt`).
- **`flutter test --no-pub --reporter expanded`:** Passed (`45/45` passed, archived in `04_EVIDENCE/test_logs/flutter_test_expanded.txt`).
- **`flutter build appbundle --release --no-pub`:** **`BLOCKED — RELEASE KEY REQUIRED`** (`exit 1`, archived in `04_EVIDENCE/build_logs/release_aab_attempt.txt`).
- **`flutter build apk --release --no-pub`:** **`BLOCKED — RELEASE KEY REQUIRED`** (`exit 1`, archived in `04_EVIDENCE/build_logs/release_apk_attempt.txt`).
- **Release AAB / APK Signatures:** `NOT VERIFIED — BLOCKED (NO RELEASE KEYSTORE)`. No dummy or debug-signed release artifacts generated.
- **Reference Debug APK Verification (`app-debug.apk`):** `SHA-256: 763B1FD21C4BE429CC3027AC55203EF3B47DFFEB372CFB5773C5CF64ED3A043C` (signed with `Android Debug` SHA-1 `1a:c7:52:c5:aa:35:46:5a:b8:7a:c7:2c:a4:14:36:ca:6d:db:f9:6a`, verified via `apksigner` — for local verification only, not release).
