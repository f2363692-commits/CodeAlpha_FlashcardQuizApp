# Build & Release Signing Instructions

## Prerequisites
- Flutter `3.41.7` / Dart `3.11.5`
- Android SDK (`minSdk: 24`, `targetSdk: 36`, JDK `17`)

## Local Quality Checks (Offline-Capable)
```powershell
cd "E:\Flashcard Quiz App\mobile"
flutter pub get --offline
flutter analyze --no-pub
flutter test --no-pub --reporter expanded
```

## Production Android Signing Setup (Required Before Release Build)
`mobile/android/app/build.gradle.kts` intentionally blocks release builds if no production keystore is configured (it will not fall back to `debug.keystore`).

1. Copy `mobile/android/key.properties.example` to `mobile/android/key.properties` (already gitignored in `mobile/android/.gitignore`):
   ```properties
   storePassword=<your-store-password>
   keyPassword=<your-key-password>
   keyAlias=<your-key-alias>
   storeFile=<path-to-your-release-keystore.jks>
   ```
   Alternatively, export environment variables: `ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`.
2. Build production artifacts:
   ```powershell
   flutter build appbundle --release --no-pub
   flutter build apk --release --no-pub
   ```
3. Verify signature with Android `apksigner` / `keytool` and record the Release SHA-1 in Google Cloud Console if enabling Google Drive AppData OAuth 2.0.
