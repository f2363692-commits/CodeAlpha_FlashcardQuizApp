# 03 — Service Test Matrix (All 18 Services)

Legend (strict separation per Section 5 & Section 22):
- **Implemented:** Code exists and inspected in `mobile/lib/`.
- **Unit:** Verified via unit tests (`fsrs5_engine_test`, `google_drive_backup_service_test`, `repositories_and_backup_test`).
- **Integration:** Verified via real DB/Disk multi-component tests (`repositories_and_backup_test`, `services_e2e_audit_test`).
- **E2E (Widget):** Verified end-to-end across UI -> Provider -> Repo -> DB -> UI refresh (`app_widget_test`, `ui_skeleton_and_theme_test`, `regression_coverage_test`, `services_e2e_audit_test`).
- **Device:** Verified live on physical Samsung Galaxy S24 Ultra (`SM-S928B` / `R5CWC4KJJ2F`).

| ID | Service | Implemented | Unit | Integration | E2E (Widget) | Physical Device (`R5CWC4KJJ2F`) | Final Classification |
|---|---|---|---|---|---|---|---|
| `SVC-01` | `AppDatabase` & Schema | `IMPLEMENTED` | `UNIT TESTED` | `INTEGRATION TESTED` | `E2E VERIFIED` | `DEVICE VERIFIED` (Cold restart SQLite persistence) | **E2E + DEVICE VERIFIED** |
| `SVC-02` | `OutboxHelper` | `IMPLEMENTED` | `UNIT TESTED` | `INTEGRATION TESTED` | `UNIT/INTEGRATION ONLY` | `NOT DIRECTLY INSPECTED` | **INTEGRATION TESTED** |
| `SVC-03` | `FlashcardRepository` | `IMPLEMENTED` | `UNIT TESTED` | `INTEGRATION TESTED` | `E2E VERIFIED` (`SVC-004`, `FND-002/003`) | `DEVICE VERIFIED` (Create w/ MP3, Cold Restart, Delete cleanup) | **DEVICE VERIFIED** |
| `SVC-04` | `DeckRepository` | `IMPLEMENTED` | `UNIT TESTED` | `INTEGRATION TESTED` | `E2E VERIFIED` (`FND-009`, `HoldToDeleteButton`) | `PARTIAL` (Uncategorized & counts visible; deck rename dialog tested via Widget) | **E2E VERIFIED** |
| `SVC-05` | `Fsrs5Engine` | `IMPLEMENTED` | `UNIT TESTED` (`5` ref tests) | `INTEGRATION TESTED` | `E2E VERIFIED` | `PARTIAL` (`FSRS Due` session & `FND-001` verified live) | **E2E VERIFIED** |
| `SVC-06` | `StudyRepository` | `IMPLEMENTED` | `UNIT TESTED` | `INTEGRATION TESTED` | `E2E VERIFIED` (`SVC-001/002`, `DEF-002`) | `DEVICE VERIFIED` (Linear 1/2 <-> 2/2 & FSRS Due queue verified live) | **DEVICE VERIFIED** |
| `SVC-07` | `StatisticsRepository` | `IMPLEMENTED` | `UNIT TESTED` | `INTEGRATION TESTED` (Raw SQL cross-check) | `E2E VERIFIED` (`FND-006`) | `DEVICE VERIFIED` (`sm_s928b_ar_rtl_dark_stats.png` verified) | **DEVICE VERIFIED** |
| `SVC-08` | `MediaStorageService` | `IMPLEMENTED` | `UNIT TESTED` | `INTEGRATION TESTED` | `E2E VERIFIED` | `DEVICE VERIFIED` (`Section 3.mp3` SAF import, copy, SHA-256 & delete) | **DEVICE VERIFIED** |
| `SVC-09` | `CardAudioPlayer` & `CardImagePreview` | `IMPLEMENTED` | `NOT APPLICABLE` (UI widget) | `INTEGRATION TESTED` (Media files on disk) | `E2E VERIFIED` (missing fallback & `SVC-005`) | `DEVICE VERIFIED` (`Section 3.mp3` Play/Pause/Resume/Card-Move/Back cleanup on `AudioFlinger`; image SAF picker `NOT VERIFIED` on device; audio completion event `NOT VERIFIED` live for 4m24s file) | **PARTIAL (`Audio Playback Verified`; Image SAF/Completion automated only)** |
| `SVC-10` | `BackupService` | `IMPLEMENTED` | `UNIT TESTED` | `INTEGRATION TESTED` (`Scenario B/D`) | `E2E VERIFIED` (`SVC-003`) | `PARTIAL` (`Export JSON` & `Export ZIP` ShareSheet verified live; SAF live import `NOT VERIFIED`) | **INTEGRATION / E2E VERIFIED (`Device Import NOT VERIFIED`)** |
| `SVC-11` | `GoogleDriveBackupService` | `IMPLEMENTED` | `UNIT TESTED` (Mock) | `NOT VERIFIED` | `PARTIAL` (UI error state mocked) | `BLOCKED` (Account Picker launched cleanly; Cloud OAuth SHA-1 client unprovisioned) | **BLOCKED BY ENVIRONMENT** |
| `SVC-12` | `SettingsRepository` | `IMPLEMENTED` | `INTEGRATION TESTED` | `INTEGRATION TESTED` | `E2E VERIFIED` | `DEVICE VERIFIED` (AR/EN & Light/Dark persisted across interactions) | **DEVICE VERIFIED** |
| `SVC-13` | `SyncDiagnosticsRepository` | `IMPLEMENTED` | `UNIT TESTED` | `INTEGRATION TESTED` (`clearAllLocalData`) | `E2E VERIFIED` (`FND-010`) | `NOT EXECUTED LIVE` (Preserved user device data per non-destructive rule) | **E2E VERIFIED** |
| `SVC-14` | `SettingsController` | `IMPLEMENTED` | `UNIT TESTED` | `INTEGRATION TESTED` | `E2E VERIFIED` | `DEVICE VERIFIED` | **DEVICE VERIFIED** |
| `SVC-15` | `GoogleAccountController` | `IMPLEMENTED` | `UNIT TESTED` (Mock) | `NOT VERIFIED` | `E2E VERIFIED` (Mock) | `PARTIAL` (Account Picker triggered; OAuth token `BLOCKED`) | **BLOCKED BY ENVIRONMENT** |
| `SVC-16` | Reactive Filter & Stream Providers | `IMPLEMENTED` | `INTEGRATION TESTED` | `INTEGRATION TESTED` | `E2E VERIFIED` | `DEVICE VERIFIED` (Card list & filter chips responsive live) | **DEVICE VERIFIED** |
| `SVC-17` | Localization & Theme Subsystem | `IMPLEMENTED` | `NOT APPLICABLE` | `NOT APPLICABLE` | `E2E VERIFIED` | `DEVICE VERIFIED` (`2x2` Matrix AR/EN × Light/Dark screenshots verified) | **DEVICE VERIFIED** |
| `SVC-18` | Motion, Shaders & Skeletons | `IMPLEMENTED` | `UNIT TESTED` (`SdfMath2D`) | `NOT APPLICABLE` | `E2E VERIFIED` (`FND-004/005/007/010`) | `DEVICE VERIFIED` (Impeller Vulkan `--profile`, `VoiceNoteVisualizer` live) | **DEVICE VERIFIED** |
