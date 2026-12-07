# Final Remediation Log (`FND-001` through `FND-010`)

- **Project:** Flashcard Quiz App (`E:\Flashcard Quiz App\mobile`)
- **Date:** 2026-12-06
- **Scope:** Closure of findings identified in audit reports `15` through `26` (`FND-001`–`FND-010`) without altering core architecture (Flutter + Riverpod + SQLite/Drift + Offline-First + FSRS-5 + Local Media + JSON/ZIP & Google Drive AppData Backup).

## Phase Summary

| Finding ID | Priority | Phase | Root Cause | File(s) Modified | Resolution | Status |
|---|---|---|---|---|---|---|
| `FND-010` | P1 | Phase 01 | `SlideToConfirm` used `LayoutBuilder`, throwing `LayoutBuilder does not support returning intrinsic dimensions` inside `AlertDialog` (`IntrinsicWidth`). | `mobile/lib/core/motion/slide_to_confirm.dart`, `mobile/lib/features/settings/presentation/settings_tab.dart` | Replaced `LayoutBuilder` with intrinsic-safe `ConstrainedBox` + `_trackKey` `RenderBox` travel calculation + `CustomPaint` (`_SlideTrackFillPainter`) and `AlignmentDirectional`; guarded async unmount in `_confirmClearAll`. | Closed |
| `FND-009` | P1 | Phase 01 | `_showDeckDialog` created `nameCtrl` / `descCtrl` locally around `showDialog` without dialog-scoped `State` disposal or double-tap guard. | `mobile/lib/features/decks/presentation/decks_tab.dart` | Extracted `_DeckDialogContent` (`StatefulWidget`) owning `_nameCtrl`/`_descCtrl` lifecycle in `initState`/`dispose`, added `_submitting` guard, and returned immutable `_DeckDialogResult`. | Closed |
| `FND-001` | P2 | Phase 02 | `StudySessionScreen._buildBottomControls` fell through to linear `Previous`/`Next` buttons in `fsrsDue` mode before `Show Answer` (`previews == null`). | `mobile/lib/features/study/presentation/study_session_screen.dart` | Added early `if (widget.mode == StudySessionMode.fsrsDue) return const SizedBox.shrink();` when `previews == null` while keeping `linear` mode navigation intact. | Closed |
| `FND-002` | P2 | Phase 02 | `_FlashcardTile` displayed `_SyncBadge` (`Pending Sync` / `بانتظار المزامنة`), implying cloud sync even though persistence is offline-first local SQLite + manual backups. | `mobile/lib/features/flashcards/presentation/study_home_tab.dart` | Removed `_SyncBadge` usage and class from `_FlashcardTile` and verified no other UI screens surface misleading sync badges while keeping DB/backup compatibility untouched. | Closed |
| `FND-003` | P2 | Phase 02 | `FlashcardRepository.watchFlashcards` computed `startOfTodayUtc` from UTC calendar day instead of local midnight converted to UTC, diverging from `StatisticsRepository`. | `mobile/lib/features/flashcards/data/flashcard_repository.dart` | Unified `startOfTodayUtc` to `DateTime(nowLocal.year, nowLocal.month, nowLocal.day).toUtc()` and added injectable `clock` parameter for deterministic timezone/midnight tests. | Closed |
| `FND-004` | P2 | Phase 02 | `_SunMoonPainter` masked the crescent with a solid `cutoutColor` circle, breaking visual transparency on custom/tinted backgrounds. | `mobile/lib/core/motion/interactive_theme_switch.dart` | Replaced solid circle mask with geometric boolean `Path.combine(PathOperation.difference, discPath, cutoutPath)`. | Closed |
| `FND-005` | P2 | Phase 02 | `SlideToConfirm` thumb icon always used `scheme.onError`, risking low contrast when `accentColor` is overridden. | `mobile/lib/core/motion/slide_to_confirm.dart` | Computed foreground contrast dynamically from `ThemeData.estimateBrightnessForColor(accent)` (`Colors.white` vs `Colors.black87`). | Closed |
| `FND-006` | P2 | Phase 02 | `_ActivityBarChart` left Y-axis used tight `reservedSize: 28` without `SideTitleWidget`, crowding/clipping `0` along the bottom baseline on narrow/RTL/large layouts. | `mobile/lib/features/statistics/presentation/statistics_tab.dart` | Added explicit `minY: 0`, dynamic `leftTitles.reservedSize` (`34`/`38`/`44`), `SideTitleWidget(space: 8)`, `bottomTitles.reservedSize: 28`, and vertical chart breathing padding (`196px` height). | Closed |
| `FND-007` | P2 | Phase 03 | `MetaballShaderBanner` stacked a `BackdropFilter` inside `OpticalGlassSurface` over its own animated painter, and CPU fallback used `MaskFilter.blur`, generating `1600` `Canvas::saveLayer` calls during profiling. Also `Opacity` widget wrapped `SlideToConfirm` label. | `mobile/lib/core/motion/optical_glass.dart`, `mobile/shaders/metaball_glass.frag`, `mobile/lib/core/motion/slide_to_confirm.dart` | Removed nested `BackdropFilter` from `MetaballShaderBanner` (rendering soft diffusion & top specular sheen inside `metaball_glass.frag` and radial gradient `ui.Gradient.radial` brushes in CPU fallback); replaced `Opacity` on `SlideToConfirm` text with alpha-blended `TextStyle.color`. Reduced `Canvas::saveLayer` by **65.25%** (`1600` -> `556`). | Closed |
| `FND-008` | P2 / Env | Phase 04 | Real hardware audio `.mp3` playback, Google Drive OAuth Cloud SHA-1 client sign-in, and iOS execution depend on external platform/cloud fixtures. | None required (`FND-008` verification only) | Documented device audio service availability (`STREAM_MUSIC`) & Android APK verification; marked hardware `.mp3` E2E playback, live Google Drive OAuth Cloud sign-in, and iOS as `NOT VERIFIED` (`BLOCKED BY ENVIRONMENT`). | Documented |

## Regression Tests Added
- `mobile/test/widget/regression_coverage_test.dart`:
  - `SettingsTab SlideToConfirm clears all local SQLite data cleanly` (updated drag distance to rendered `SlideToConfirm` width; `FND-010`)
  - `SettingsTab SlideToConfirm incomplete drag and cancel preserve local SQLite data` (`FND-010`)
  - `DecksTab create, cancel, and edit dialog manages controllers cleanly without duplicate saves` (`FND-009`)
  - `FND-002: StudyHomeTab hides misleading Pending Sync badges on cards`
  - `FND-006: StatisticsTab renders 0 baseline tick cleanly inside narrow LTR and RTL bounds`
- `mobile/test/widget/app_widget_test.dart`:
  - `FND-001: fsrsDue hides disabled Previous/Next before Show Answer while linear preserves navigation`
- `mobile/test/unit/repositories_and_backup_test.dart`:
  - `FND-003 overdue boundary aligns watchFlashcards with local midnight across days`
- `mobile/test/widget/motion_components_test.dart`:
  - `FND-004: InteractiveThemeSwitch uses background-independent crescent path cutout in LTR and RTL`
  - `FND-005: SlideToConfirm computes thumb icon contrast from accent brightness`
  - `FND-007: MetaballShaderBanner avoids BackdropFilter saveLayer overhead while preserving OpticalGlassSurface API`
