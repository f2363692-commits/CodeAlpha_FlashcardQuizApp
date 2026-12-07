# Final Security & Data Integrity Audit

Audit executed directly against `E:\Flashcard Quiz App\mobile` source files and Android build configuration on `2026-12-06`.

| Check | Result | Concrete Evidence |
|---|---|---|
| **Secrets / Hardcoded Credentials** | **PASS** | `Select-String` across `mobile/lib/**/*.dart` returned `0` matches for `password`, `secret`, `client_secret`, or `AIza`. |
| **Android Keystore & `.gitignore` Hygiene** | **PASS** | `mobile/android/.gitignore` excludes `key.properties`, `**/*.keystore`, and `**/*.jks`. `key.properties.example` contains empty template keys only. Release Gradle guard blocks unsigned/debug-signed release output. |
| **No Debug Info Leakage in Logs** | **PASS** | `Select-String` across `mobile/lib/**/*.dart` returned `0` `print(` or `debugPrint(` calls exposing flashcard/user content; `logcat` on cold launch showed runtime initialization only. |
| **ZIP Extraction & Path Traversal Guard** | **PASS** | `BackupService._validateArchiveEntryPath` rejects entries containing `..`, `:`, leading `/`, or `\`; `_decodeZipSafely` catches corrupt archives cleanly (`repositories_and_backup_test.dart`). |
| **Media Validation & Magic Bytes** | **PASS** | `MediaStorageService` enforces extension allowlists (`.jpg/.jpeg/.png/.webp`, `.mp3/.m4a/.wav/.ogg`), byte limits (`5 MB` image / `15 MB` audio), `_matchesMagicBytes`, and SHA-256 checksums on import. Note: backup payload JSON & SQLite DB are plain unencrypted local app-private files (no unverified encryption claimed). |
| **SQLite Foreign Keys, Migrations & Transactions** | **PASS** | `AppDatabase.beforeOpen` executes `PRAGMA foreign_keys = ON`; `tables.dart` defines `KeyAction.setNull` on deck deletion and `KeyAction.cascade` on card children; `schemaVersion = 2` upgrade is idempotent; all multi-table mutations & imports execute inside `_db.transaction(...)` with media rollback on failure. |
| **FSRS State Integrity** | **PASS** | Version-pinned (`fsrs-5` / `default-w19-v5`), `ReviewLogs` append-only, re-queued `Again` transitions persist updated state (`DEF-002`). |
| **Android Permissions Least Privilege** | **PASS** | `AndroidManifest.xml` declares only `android.permission.INTERNET` (for optional Google Drive `drive.appdata` backup). No broad `READ_EXTERNAL_STORAGE`, `RECORD_AUDIO`, camera, or location permissions requested (`file_picker` uses SAF). |
