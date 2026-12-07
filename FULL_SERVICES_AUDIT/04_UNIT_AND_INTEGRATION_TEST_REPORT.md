# 04 — Unit & Integration Test Report

- **Command Executed After Final Code Edit:** `flutter test --no-pub --reporter expanded`
- **Static Analysis (`flutter analyze --no-pub`):** `No issues found! (ran in 7.0s)`
- **Total Automated Tests:** `52` (`45` prior baseline + `7` new integration & defect-regression tests in `test/integration/services_e2e_audit_test.dart`)
- **Passed:** `52` | **Failed:** `0` | **Skipped:** `0`

## Suite Inventory & Coverage

| Suite File | Layer | Count | Results | Verified Scope |
|---|---|---|---|---|
| `test/unit/fsrs5_engine_test.dart` | Unit | `5` | `5/5 Passed` | FSRS-5 weights/versions, initial ratings, clamping, forgetting curve decay, same-day short-term stability (`DEF-003`) |
| `test/unit/google_drive_backup_service_test.dart` | Unit (Mocked GoogleSignIn) | `2` | `2/2 Passed` | Sign-in profile mapping, `ApiException 10` graceful error, auth prerequisite on upload |
| `test/unit/repositories_and_backup_test.dart` | Repository Integration | `11` | `11/11 Passed` | Blank validation, `BR-05` uncategorized cards, bilingual search + outbox, FSRS review/stats feed, `MediaStorageService` MIME/size/magic-bytes, ZIP/JSON backup + traversal + corrupt rejection, `DEF-004`/`005`/`007`/`008`/`011`/`013`, `FND-003` local-midnight Overdue boundary |
| `test/integration/services_e2e_audit_test.dart` | Full Multi-Service Integration & Widget E2E | `7` | `7/7 Passed` | Scenario A/E file-backed SQLite restart & independent raw stats cross-check; Scenario B/C/D ZIP SHA-256 restore, deck move/delete, corrupt ZIP rollback; `SVC-001` rating double-tap lock; `SVC-002` session load error & retry; `SVC-003` FilePicker cancel/exception handling; `SVC-004` delete failure SnackBar; `SVC-006` `Uncategorized` (`deckId: ''`) session creation & study launch with SQLite FKs enabled |
| `test/widget/app_widget_test.dart` | Widget E2E | `5` | `5/5 Passed` | Linear `Show Answer` + `Previous`/`Next` bounds, live AR RTL <-> EN LTR switch, validation, FSRS `Again` re-queue (`DEF-002`), `FND-001` hidden nav buttons pre-reveal in `fsrsDue` |
| `test/widget/regression_coverage_test.dart` | Widget E2E | `9` | `9/9 Passed` | Statistics Skeleton->Error->Data, Decks `HoldToDeleteButton`, DeckDetail skeleton & missing media, StudySession delete completion, `SlideToConfirm` confirm/cancel (`FND-010`), `_DeckDialogContent` (`FND-009`), no `Pending Sync` (`FND-002`), `StatisticsTab` narrow LTR/RTL `0` tick bounds (`FND-006`) |
| `test/widget/ui_skeleton_and_theme_test.dart` | Widget E2E | `6` | `6/6 Passed` | Dark/Light skeleton tokens, tab skeletons, Dark mode toggle & persistence, search clear + edit/delete, hide answer & `PopScope` discard guard |
| `test/widget/motion_components_test.dart` | Widget / Graphics | `7` | `7/7 Passed` | `SdfMath2D`, `LiquidCopyButton`, `HoldToDeleteButton`, `SlideToConfirm` LTR/RTL & `FND-005` contrast, reduce-motion/Semantics, `FND-004` crescent `Path.combine`, `FND-007` zero-`BackdropFilter` banner |
