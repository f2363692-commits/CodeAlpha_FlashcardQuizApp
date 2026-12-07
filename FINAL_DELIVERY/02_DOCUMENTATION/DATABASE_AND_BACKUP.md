# Database & Backup Design

- **Database Engine:** SQLite via `drift` (`NativeDatabase.createInBackground` in `app_database.dart`).
- **Schema Version:** `2` (tables: `Decks`, `Flashcards`, `CardMediaItems`, `FsrsStates`, `ReviewLogs`, `StudySessions`, `UserPreferences`, `SyncOutbox`, `SyncCursors`, `BackupRecords`).
- **Referential Integrity:** `PRAGMA foreign_keys = ON` enforced on open; deleting a deck nulls `deck_id` (`KeyAction.setNull`), deleting a card cascades to `CardMediaItems`, `FsrsStates`, and `ReviewLogs` (`KeyAction.cascade`).
- **Local Backup (`BackupService`):**
  - `exportJsonFile()` / `exportZipFile()` write to `<appDocs>/backups/`.
  - `importFromFile()` validates JSON schema version (`1.0.0`), rejects unsafe ZIP entry paths (`/`, `\`, `..`, `:`), verifies SHA-256 media checksums and magic bytes, and executes atomically inside `_db.transaction(...)` with orphan-file rollback cleanup on error.
- **Google Drive AppData (`GoogleDriveBackupService`):** Uses `google_sign_in` (`drive.DriveApi.driveAppdataScope`) + `googleapis` REST client without Firebase; stores backups privately in `appDataFolder`.
