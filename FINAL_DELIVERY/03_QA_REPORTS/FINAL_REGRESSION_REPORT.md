# Final Regression Report

- **Command Executed:** `flutter test --no-pub --reporter expanded` (archived in `FINAL_DELIVERY/04_EVIDENCE/test_logs/flutter_test_expanded.txt`)
- **Static Analysis:** `flutter analyze --no-pub` -> `No issues found! (ran in 8.6s)`
- **Total Tests:** `45`
- **Passed:** `45`
- **Failed:** `0`
- **Skipped:** `0`
- **Comparison with Prior Baseline (`45/45`):** `45/45` maintained with **zero regressions** after Android `build.gradle.kts` signing hardening.

## Test Suite Breakdown

| Suite | Count | Result | Coverage Highlights |
|---|---|---|---|
| `test/unit/fsrs5_engine_test.dart` | `5` | `5 Passed` | FSRS-5 version pinning, ratings (`Again`/`Hard`/`Good`/`Easy`), difficulty clamp, max interval, short-term stability (`DEF-003`) |
| `test/unit/google_drive_backup_service_test.dart` | `2` | `2 Passed` | Mocked sign-in profile, `ApiException 10` error wrapping, authenticated prerequisite |
| `test/unit/repositories_and_backup_test.dart` | `11` | `11 Passed` | CRUD validation, deck deletion (`BR-05`), bilingual search, outbox, media MIME/magic-bytes, ZIP/JSON integrity + path traversal + SHA-256, `FND-003` local-midnight overdue parity |
| `test/widget/app_widget_test.dart` | `5` | `5 Passed` | Linear `Show Answer`/`Previous`/`Next`, AR RTL / EN LTR switch, validation, FSRS re-queue (`DEF-002`), `FND-001` hidden nav buttons before reveal in `fsrsDue` |
| `test/widget/regression_coverage_test.dart` | `9` | `9 Passed` | Statistics states & `FND-006` `0` tick bounds (`LTR`/`RTL`), Decks `HoldToDeleteButton` & `FND-009` `_DeckDialogContent`, `SlideToConfirm` confirm/cancel (`FND-010`), `FND-002` no `Pending Sync` badge |
| `test/widget/ui_skeleton_and_theme_test.dart` | `6` | `6 Passed` | Theme tokens, skeletons, dark mode toggle persistence, search clear, card edit/delete, hide answer & discard guard |
| `test/widget/motion_components_test.dart` | `7` | `7 Passed` | 2D SDF, `LiquidCopyButton`, `HoldToDeleteButton`, `SlideToConfirm` (`FND-005` contrast + LTR/RTL), reduce-motion/Semantics, `FND-004` crescent `Path.combine`, `FND-007` zero-`BackdropFilter` banner |

## Finding Regression Verification
All remediated findings (`FND-001`, `FND-002`, `FND-003`, `FND-004`, `FND-005`, `FND-006`, `FND-007`, `FND-009`, `FND-010`) remain verified passing in automated tests with zero skipped or relaxed assertions.
