# 15 — Remediation Log (Phases 03–17)

- **Rollback Point Preserved:** Pre-edit backups stored in `C:\Users\ASUS\.gemini\antigravity\brain\1b166ad9-4940-467e-a951-9bcad8bcd91a\scratch\svc_backups\`.
- **Architecture & Backward Compatibility:** Zero database schema changes (`schemaVersion` remains `2`), zero backup schema changes (`1.0.0`), zero new dependencies, zero Firebase/Laravel additions, and all prior `FND-001`–`FND-010` fixes preserved intact.

## Changes Applied
1. **`mobile/lib/features/study/presentation/study_session_screen.dart`** (`SVC-001`, `SVC-002`, `SVC-004`):
   - Added `_isRating`, `_hasLoadError`, and `_loadGeneration` state fields.
   - Guarded `_rateCard` against concurrent taps (`_isRating`) with `try/catch/finally` error SnackBar fallback; disabled `_RatingButton`, edit, and delete icons while rating commits.
   - Wrapped `_loadSession()` in `try/catch` with `Error + Retry` view and generation cancellation guard.
   - Wrapped `_deleteCurrentCard()` in `try/catch` before removing card from `_cards`.
2. **`mobile/lib/features/settings/presentation/settings_tab.dart`** (`SVC-003`):
   - Added `if (_busyBackup) return;` guard on `_exportBackup`, `_importBackup`, `_uploadToGoogleDrive`, and `_restoreFromGoogleDrive`.
   - Moved `FilePicker.platform.pickFiles(...)` inside `_importBackup`'s `try/catch/finally` block and used `.firstOrNull?.path`.
3. **`mobile/lib/features/flashcards/presentation/study_home_tab.dart`** (`SVC-004`):
   - Wrapped `moveFlashcardToDeck` and `deleteFlashcard` inside `try/catch` displaying `SnackBar(l10n.errorGeneric)`.
4. **`mobile/lib/features/flashcards/presentation/flashcard_form_screen.dart`** (`SVC-003` safety consistency):
   - Switched `result?.files.single.path` to `result?.files.firstOrNull?.path`.
5. **`mobile/lib/features/media/presentation/card_media_widgets.dart`** (`SVC-005`):
   - Added `textDirection: TextDirection.ltr` to audio `MM:SS / MM:SS` timer `Text` for clean Arabic RTL display.
6. **`mobile/lib/features/study/data/study_repository.dart` & `mobile/lib/features/flashcards/data/flashcard_repository.dart`** (`SVC-006`):
   - Normalized empty/whitespace `deckId` (`''` Uncategorized sentinel) to SQL `null` in `StudyRepository.startSession`, `FlashcardRepository.createFlashcard`, and `FlashcardRepository.updateFlashcard` so foreign-key inserts succeed under `PRAGMA foreign_keys = ON`.
7. **`mobile/test/integration/services_e2e_audit_test.dart`** (New Integration & Defect Regression Suite):
   - Added `7` comprehensive tests covering Scenarios A/B/C/D/E + `SVC-001` through `SVC-004` + `SVC-006` (`52/52` total passing).
