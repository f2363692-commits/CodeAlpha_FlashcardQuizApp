# 05 — End-to-End (E2E) Scenarios Report

Covers Phases 03–08 & Phase 15 end-to-end execution across `UI -> State/Controller -> Service/Repository -> Storage -> UI`.

| Scenario / Flow | Test Evidence | Outcome |
|---|---|---|
| **Scenario A — Complete Learning Lifecycle** (Deck -> Card + Image + MP3 -> FSRS Review -> Update preserving FSRS -> Independent Stats Match -> Cold SQLite Reopen) | `services_e2e_audit_test.dart` (`Scenario A & E`) + physical card CRUD/FSRS/Restart on `R5CWC4KJJ2F` | **PASS** |
| **Scenario B — Backup & Full Isolated Restore** (JSON/ZIP export -> SHA-256 -> import into independent DB + media storage -> use restored records) | `services_e2e_audit_test.dart` (`Scenario B, C & D`) + `Export JSON`/`Export ZIP` live ShareSheet on `R5CWC4KJJ2F` | **PASS** (SAF live import `NOT VERIFIED` on device; tested via `FakeFilePicker` & direct ZIP API) |
| **Scenario C — Deck Modification Integrity** (Move card between decks, update deck metadata, delete deck -> Uncategorized `deckId = null`, stats updated) | `services_e2e_audit_test.dart` + `regression_coverage_test.dart` (`_DeckDialogContent`, `HoldToDeleteButton`) | **PASS** |
| **Scenario D — Failure Recovery & Rollback** (Corrupt ZIP import throws `BackupFormatException`, rolls back DB cleanly with zero data loss, retries with valid ZIP) | `services_e2e_audit_test.dart` + `SVC-002`, `SVC-003`, `SVC-004` widget failure tests | **PASS** |
| **Scenario E — Offline-First Lifecycle** (File-backed SQLite open/close/reopen persistence + zero backend dependencies + live `am force-stop` cold relaunch on `R5CWC4KJJ2F`) | `services_e2e_audit_test.dart` + live device restart test | **PASS** |
| **Audio Hardware `.mp3` SAF E2E** (Import `Section 3.mp3` via Android SAF -> Magic Bytes/SHA-256 -> Play -> Pause -> Resume -> Next Card & Back stop `AudioTrack`) | Live hardware execution on `R5CWC4KJJ2F` (`MediaPlayerNative`, `AudioSink`, `AudioFlinger` + visual `VoiceNoteVisualizer`) | **PASS** (Playback completion callback `NOT VERIFIED` on 4m24s track) |
| **Google Drive AppData Live OAuth Backup** | Live Google Account Picker launched on `R5CWC4KJJ2F`; Cloud Console OAuth 2.0 Android SHA-1 not provisioned | **BLOCKED BY ENVIRONMENT** |
