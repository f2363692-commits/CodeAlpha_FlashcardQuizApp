# 13 — Riverpod & State Management Audit Report (Phase 11)

Audited all Riverpod providers & `StateNotifier` controllers defined in `lib/app/providers.dart` and widget consumers across `lib/features/*/presentation/`.

| Provider / Controller | Type | Lifecycle & Error Safety Audit | Result |
|---|---|---|---|
| `sharedPreferencesProvider` | `Provider<SharedPreferences>` | Overridden synchronously in `main.dart`; no async initialization gap | **PASS** |
| `appDatabaseProvider` | `Provider<AppDatabase>` | Single instance per scope; `ref.onDispose(db.close)` guarantees clean close on teardown | **PASS** |
| `settingsControllerProvider` | `StateNotifierProvider<SettingsController, AppSettingsState>` | Loads synchronously from `SettingsRepository`; updates state after awaiting `SharedPreferences` writes | **PASS** |
| `googleAccountControllerProvider` | `StateNotifierProvider<GoogleAccountController, AsyncValue<GoogleAccountProfile?>>` | Uses `if (mounted)` in `_init()`, `AsyncValue.guard` in `signIn()`; **Observation:** `signOut()` awaits `_drive.signOut()` without explicit `try/catch` or `if (mounted)` guard if container disposes mid-signout (low risk since UI caller wraps in `try/catch`) | **PASS** *(Low-risk observation noted)* |
| `filteredFlashcardsProvider` | `StreamProvider<List<FlashcardItem>>` | Watches `searchQueryProvider`, `selectedDeckFilterProvider`, `cardStatusFilterProvider`, `cardSortOrderProvider`; Drift `readsFrom` triggers re-query on deck rename, FSRS review, card CRUD, and media updates (`DEF-005`) | **PASS** |
| `decksStreamProvider`, `uncategorizedCountProvider`, `uncategorizedDueCountProvider`, `statisticsSummaryProvider` | `StreamProvider` | Re-evaluate SQLite queries atomically on table changes; `StatisticsTab` handles `loading`, `error` + `Retry` (`ref.invalidate`), and `data` cleanly | **PASS** |
| Local `StatefulWidget` State (`StudySessionScreen`, `FlashcardFormScreen`, `SettingsTab`, `DecksTab`) | `ConsumerStatefulWidget` | Fixed concurrency & error-state gaps: `_isRating` lock (`SVC-001`), `_hasLoadError` + generation cancellation + `_disposed` check (`SVC-002`), `_busyBackup` re-entry guard (`SVC-003`), CRUD error SnackBars (`SVC-004`), `_DeckDialogContent` disposal (`FND-009`) | **PASS (Post-Fix)** |
