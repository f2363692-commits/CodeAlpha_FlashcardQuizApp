# 10 — Backup & Restore Verification Report (Phase 08)

- **Services:** `BackupService` (`backup_service.dart`), `SettingsTab` (`settings_tab.dart`), `MediaStorageService`, `FilePicker` (SAF), `SharePlus`.

## Format & Scope Verification
- **JSON Schema:** `schema_version = "1.0.0"`, `algorithm_version = "fsrs-5"`. Includes active `decks`, `flashcards`, `fsrs_states`, `review_logs`, and `card_media` metadata.
- **Settings Exclusion Confirmed (`CANDIDATE-5`):** App UI settings (`SharedPreferences`: `locale`, `themeMode`, `desiredRetention`, `maximumIntervalDays`) are intentionally local-device preferences and are **not** included in JSON/ZIP backups (accurately documented rather than altering schema `1.0.0`).
- **ZIP Bundle Contents:** `data.json`, `manifest.json` (`card_count`, `deck_count`, `media_count`, `exported_at`), and `media/{images|audio}/<media_id><ext>`.

## Safety, Strategy & Failure Matrix

| Test Case | Verification Evidence | Result |
|---|---|---|
| JSON Export & Valid Schema Import | `repositories_and_backup_test.dart` + live `Export JSON` ShareSheet on `R5CWC4KJJ2F` (`flashcards_backup_1796532438081.json`) | **PASS** |
| ZIP Export (DB + Media + Manifest) & Restore to Isolated DB | `services_e2e_audit_test.dart` (`Scenario B`) + live `Export ZIP` ShareSheet on `R5CWC4KJJ2F` | **PASS** |
| Duplicate Strategies (`skip`, `overwrite`, `importAsCopy`) & Deleted Deck Remap | `repositories_and_backup_test.dart` (`DEF-004`) | **PASS** |
| Media SHA-256 Checksum & Orphan Prevention | `repositories_and_backup_test.dart` (`DEF-004`) + `services_e2e_audit_test.dart` | **PASS** |
| ZIP-Slip Path Traversal Rejection (`../`, `/`, `\`, `:`) | `repositories_and_backup_test.dart` | **PASS** |
| Corrupted JSON / Truncated ZIP / Unsupported Schema Rejection & Rollback | `repositories_and_backup_test.dart` + `services_e2e_audit_test.dart` (`Scenario D`) | **PASS** |
| `FilePicker` Cancel, Empty Selection & `PlatformException` (`SVC-003`) | `services_e2e_audit_test.dart` (`SVC-003`) | **PASS** (Fixed & Verified) |
| Live On-Device SAF Import Selection (`SettingsTab -> Import Backup`) | Interactive SAF file pick verified separately on `FlashcardFormScreen`; `Import Backup` SAF end-to-end tap on device `NOT VERIFIED` | **NOT VERIFIED ON DEVICE** |
