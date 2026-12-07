# 02 — Service Dependency & Data Flow Audit (Phase 02)

Every runtime service flow in `E:\Flashcard Quiz App\mobile` is mapped end-to-end below against the **10 Flow Verification Criteria** from Phase 02 (`UI Input`, `Validation`, `Repository Routing`, `Transactions`, `Exception Handling`, `Riverpod Update`, `UI Refresh`, `Failure Messaging`, `Resource Cleanup`, `Restart Persistence`).

> Findings marked **"⚠ AUDIT TARGET"** indicate potential gaps spotted statically during Phases 01–02 that will be runtime-tested and confirmed in Phases 03–17 before applying any fixes.

---

## 1. End-to-End Dependency Architecture

```text
FlashcardQuizApp (ConsumerWidget)
  ├─ watches settingsControllerProvider ──▶ SettingsController ──▶ SettingsRepository ──▶ SharedPreferences
  └─ AppShell (IndexedStack: 4 Tabs)
       ├─ Tab 1: StudyHomeTab
       │    ├─ watches filteredFlashcardsProvider ──▶ FlashcardRepository ──▶ AppDatabase (SQLite)
       │    ├─ watches statisticsSummaryProvider  ──▶ StatisticsRepository ──▶ AppDatabase (SQLite)
       │    ├─ watches decksStreamProvider / uncategorizedDueCountProvider ──▶ DeckRepository ──▶ AppDatabase
       │    ├─ ──▶ FlashcardFormScreen ──▶ MediaStorageService + FlashcardRepository
       │    └─ ──▶ StudySessionScreen ──▶ StudyRepository + Fsrs5Engine + CardAudioPlayer
       ├─ Tab 2: DecksTab
       │    ├─ watches decksStreamProvider / uncategorizedCountProvider ──▶ DeckRepository ──▶ AppDatabase
       │    └─ ──▶ DeckDetailScreen ──▶ FlashcardRepository + StudySessionScreen
       ├─ Tab 3: StatisticsTab
       │    └─ watches statisticsSummaryProvider ──▶ StatisticsRepository ──▶ AppDatabase (SQLite)
       └─ Tab 4: SettingsTab
            ├─ ──▶ SettingsController ──▶ SettingsRepository
            ├─ ──▶ GoogleAccountController ──▶ GoogleDriveBackupService ──▶ BackupService + Drive v3
            ├─ ──▶ BackupService ──▶ MediaStorageService + AppDatabase + FilePicker / SharePlus
            └─ ──▶ SyncDiagnosticsRepository.clearAllLocalData() ──▶ AppDatabase + MediaStorageService
```

---

## 2. Detailed Data Flows & 10-Point Verification

### Flow 1 — Flashcard Create / Update / Delete / Move
`FlashcardFormScreen` / `StudyHomeTab` → `flashcardRepositoryProvider` (`FlashcardRepository`) → `MediaStorageService` + `AppDatabase` (`_db.transaction` + `enqueueOutboxEvent`) → SQLite (`flashcards`, `fsrs_states`, `card_media`, `sync_outbox`) → reactive streams `filteredFlashcardsProvider`, `decksStreamProvider`, `statisticsSummaryProvider` → UI update.

1. **UI reaches right service:** Yes (`FlashcardFormScreen._save` / `StudyHomeTab` call `FlashcardRepository`).
2. **Input validation:** Yes — UI form validator (`trim().isEmpty`) AND repository `ValidationException` (`BR-01`).
3. **Correct repository:** Yes (`FlashcardRepository`).
4. **Transactions:** Yes (`_db.transaction` wraps card + initial FSRS + media rows + outbox).
5. **Exceptions handled:** `FlashcardFormScreen._save` catches `ValidationException` + generic errors via SnackBar; **⚠ AUDIT TARGET:** `StudyHomeTab._confirmDelete` (`line 525`) and `_showMoveDeckDialog` call `deleteFlashcard` / `moveFlashcardToDeck` without visible `try/catch` SnackBar if SQLite throws!
6. **Riverpod update:** Automatic via Drift `customSelect('SELECT 1', readsFrom: ...).watch()`.
7. **UI refresh:** Verified live (`filteredFlashcardsProvider` + `statisticsSummaryProvider`).
8. **Failure messages:** Handled in `FlashcardFormScreen`, needs audit on `StudyHomeTab` move/delete.
9. **Resource cleanup:** `_questionCtrl`/`_answerCtrl` disposed; canceled staged media files deleted in `_cancel()`.
10. **Restart persistence:** Stored in SQLite `flashcard_quiz_app.sqlite` + `<appDocs>/media/`.

---

### Flow 2 — Deck Create / Edit / Delete (`Uncategorized` Migration)
`DecksTab` (`_DeckDialogContent`, `HoldToDeleteButton`) → `deckRepositoryProvider` (`DeckRepository`) → `AppDatabase` (`_db.transaction`) → SQLite (`decks`, `flashcards`, `sync_outbox`) → `decksStreamProvider`, `filteredFlashcardsProvider`, `statisticsSummaryProvider` → UI update.

1. **UI reaches right service:** Yes (`DecksTab` passes `_DeckDialogResult` to `createDeck`/`updateDeck`).
2. **Validation:** Form validator + `ValidationException` on empty trimmed name. Duplicate deck names are permitted intentionally unless checked (`check BR rules in Phase 04`).
3. **Repository:** `DeckRepository`.
4. **Transactions:** Yes (`createDeck`, `updateDeck`, `deleteDeck`).
5. **Exceptions:** `_showDeckDialog` catches `ValidationException` and generic errors cleanly; **⚠ AUDIT TARGET:** `_confirmDeleteDeck` (`DecksTab`) should verify error handling & duplicate tap safety!
6. **Riverpod update & 7. UI refresh:** Live Drift streams reading `{_db.decks, _db.flashcards, _db.fsrsStates}`.
8. **Resource cleanup:** `_DeckDialogContent` disposes `_nameCtrl` & `_descCtrl` in `State.dispose()` (`FND-009`).
9. **Restart persistence:** Persisted in SQLite.

---

### Flow 3 — FSRS-5 Spaced Repetition & Study Session
`StudySessionScreen` → `studyRepositoryProvider` (`StudyRepository`) + `spacedRepetitionEngineProvider` (`Fsrs5Engine`) → `AppDatabase` (`_db.transaction`) → SQLite (`fsrs_states`, `review_logs`, `study_sessions`, `sync_outbox`) → `StudySessionScreen` local queue + Drift stream triggers (`decksStreamProvider`, `statisticsSummaryProvider`, `filteredFlashcardsProvider`) → UI update.

1. **UI reaches right service:** Yes (`_loadSession`, `_rateCard`, `dispose`/`endSession`).
2. **Validation:** `Fsrs5Engine` validates `weights.length >= 19` (`ArgumentError`).
3. **Repository:** `StudyRepository`.
4. **Transactions:** Yes (`recordReview` updates `fsrs_states`, inserts `review_logs`, updates `study_sessions`, appends `sync_outbox` atomically).
5. **Exceptions:** **⚠ AUDIT TARGET (`StudySessionScreen`):**
   - `_loadSession()` lacks error `try/catch` (if SQLite fails during load, `_isLoading` could stick `true`).
   - `_rateCard()` lacks a concurrent `_isRating` lock flag — rapid double taps on rating buttons before `await recordReview` finishes could record duplicate reviews (`Phase 05` investigation!).
6. **Riverpod update & 7. UI refresh:** Drift reactive queries refresh Stats/Decks/Home; `StudySessionScreen` updates `_cards` list & re-queues `Again` with updated `outcome.nextState` (`DEF-002`).
7. **Cleanup:** `dispose()` sets `_disposed = true` and closes session cleanly (`endSession`).

---

### Flow 4 — Statistics Aggregation
`StatisticsTab` / `StudyHomeTab` / `SettingsTab` → `statisticsSummaryProvider` → `StatisticsRepository` → SQLite (`flashcards`, `decks`, `fsrs_states`, `review_logs`) → `StatisticsSummary` → Charts & KPI Cards.

1. **Data flow:** Reads via Drift `customSelect('SELECT 1', readsFrom: ...).watch().asyncMap((_) => computeSummary())`.
2. **Local midnight consistency:** Overdue (`s.dueAt < startOfTodayUtcMs`) & 14-day buckets align with `FlashcardRepository` (`FND-003`).
3. **Error/Retry:** `StatisticsTab` handles `loading` (`StatisticsSkeleton`), `error` (`Retry` via `ref.invalidate(statisticsSummaryProvider)`), and empty reviews cleanly.

---

### Flow 5 — Local Media Attachment & Audio Playback
`FlashcardFormScreen` (`ImagePicker` / `FilePicker`) → `MediaStorageService.importFile()` (validate extension, size, magic bytes, SHA-256, copy to `<appDocs>/media/{images,audio}`) → `FlashcardRepository` → `StudySessionScreen` → `CardAudioPlayer` (`AudioPlayer`) / `CardImagePreview` (`Image.file`).

1. **Validation:** Extension + `5MB`/`15MB` limit + `_matchesMagicBytes` + SHA-256.
2. **Cleanup:** `CardAudioPlayer.dispose()` cancels 4 stream subscriptions + disposes `AudioPlayer`; **⚠ AUDIT TARGET:** Verify `didUpdateWidget` / moving to next card stops active playback cleanly (`_player?.stop()` vs `_disposePlayer()` in `didUpdateWidget`)! Notice in `StudySessionScreen`: `CardAudioPlayer` has `localPath: card.audioMedia!.localPath`, check whether switching cards when two consecutive cards both have audio triggers `didUpdateWidget` cleanly and stops previous audio (`line 103` calls `_disposePlayer()` -> `_player.dispose()`, good to test explicitly!).

---

### Flow 6 — Local JSON/ZIP Backup & Google Drive AppData Backup
`SettingsTab` → `backupServiceProvider` (`BackupService`) / `googleAccountControllerProvider` / `googleDriveBackupServiceProvider` (`GoogleDriveBackupService`) → `MediaStorageService` + `AppDatabase` (`_db.transaction`) + `FilePicker` / `SharePlus` / Google Sign-In & Drive v3.

1. **Safety & Validation:** `_validateArchiveEntryPath` blocks ZIP-slip; `_decodeAndValidateJson` checks `schema_version` (`1.0.0`) & non-empty fields; SHA-256 + magic bytes checked per attachment; `restore` wraps SQLite writes in `_db.transaction` and deletes newly copied files on error.
2. **⚠ AUDIT TARGET (`SettingsTab._importBackup` line 79):** Calls `FilePicker.platform.pickFiles(...)` *outside* `try/catch`! Also check `GoogleDriveBackupService` / `BackupService` error cases and whether `SettingsController` needs any invalidation (note Drift streams auto-notify on DB transaction!).

---

### Flow 7 — Settings, Localization, Theme & Full Reset
`SettingsTab` → `SettingsController` (`settingsControllerProvider`) → `SettingsRepository` → `SharedPreferences` → `FlashcardQuizApp` rebuilds `MaterialApp` (`locale`, `themeMode`).  
Reset flow: `SettingsTab._confirmClearAll` → `SlideToConfirm` inside `AlertDialog` (`FND-010`) → `SyncDiagnosticsRepository.clearAllLocalData()` (`_db.transaction` deletes 9 tables + `MediaStorageService.clearAllMedia()` + delete `backups/`) + `GoogleAccountController.signOut()`.

---

## 3. Summary of Potential Issues Flagged for Phases 03–17 Investigation

| Pre-Audit ID | Location | Concern to Verify in Phases 03–17 |
|---|---|---|
| `CANDIDATE-1` | `study_session_screen.dart` (`_rateCard`) | Possible duplicate `recordReview` if rating button tapped twice before transaction finishes. |
| `CANDIDATE-2` | `study_session_screen.dart` (`_loadSession`) | Missing `try/catch` around `_studyRepo.loadStudyCards` / `startSession`. |
| `CANDIDATE-3` | `settings_tab.dart` (`_importBackup`) | `FilePicker.platform.pickFiles` called outside `try/catch` and should verify single selection / error SnackBar. |
| `CANDIDATE-4` | `study_home_tab.dart` / `decks_tab.dart` | Verify error handling on `deleteFlashcard`, `moveFlashcardToDeck`, `deleteDeck`, and duplicate deck names rules. |
| `CANDIDATE-5` | `SettingsRepository` vs `UserPreferences` table | Confirm `UserPreferences` Drift table usage vs `SharedPreferences` documentation/backup scope. |
