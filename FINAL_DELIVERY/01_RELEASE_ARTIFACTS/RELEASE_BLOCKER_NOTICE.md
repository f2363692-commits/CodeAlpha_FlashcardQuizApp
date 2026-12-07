# Release Artifacts Status — `BLOCKED — RELEASE KEY REQUIRED`

In strict compliance with release signing rules:

- `app-release.aab` and `app-release.apk` are **not** included because no production Android release keystore (`mobile/android/key.properties` or `ANDROID_KEYSTORE_*` environment variables) is present on this workstation.
- Debug-signed artifacts are **not** substituted as release deliverables.
- `mobile/android/app/build.gradle.kts` now enforces production signing for any `*Release` Gradle task (verified by running `flutter build appbundle --release --no-pub` and `flutter build apk --release --no-pub`, both failing safely with `BLOCKED — RELEASE KEY REQUIRED`).

See `../02_DOCUMENTATION/BUILD_AND_INSTALLATION.md` for exact steps to supply your keystore locally and generate signed `app-release.aab` and `app-release.apk`.
