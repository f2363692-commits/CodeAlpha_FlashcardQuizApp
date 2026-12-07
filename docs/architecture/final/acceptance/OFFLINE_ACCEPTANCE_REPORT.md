# Offline Acceptance Report

**Audit Date:** 2026-12-07 (AST)  
**Device:** Samsung Galaxy S24 Ultra (`SM-S928B`, `R5CWC4KJJ2F`)  
**Build:** `app-release.apk` v1.0.0 (`SHA-256: 13A7CCF6B9ECE2E7818DB42259AF7467DC11C4A777AA41374C2CBC1C8C477562`)

---

## Offline Verification Results

| Test ID | Scenario | Result | Timestamp | Actual Evidence / Notes |
|---|---|---|---|---|
| **OFF-01** | Chat & Local Document Persistence Across Force-Stop & Restart (`SM-S928B`) | **PASS** | 2026-12-07 06:46 AST | Executed `adb shell am force-stop com.flashcardquiz.flashcard_quiz_app` and relaunched `MainActivity`; `محادثة دراسية #1 (gemini-3.5-flash-lite • 1 مستندات)` and uploaded local document remained intact. |
| **OFF-02** | Live Wi-Fi-Disabled Walkthrough on `SM-S928B` (Cards, FSRS-5 Review, Decks, Stats, Local Docs) | **NOT TESTED** | 2026-12-07 06:49 AST | Wi-Fi was not forcibly disabled via ADB because the owner was actively using the phone. Requires a 2-minute interactive Airplane Mode check by the owner on `SM-S928B`. |
| **OFF-03** | SQLite Local DB Integrity, Foreign Keys, WAL Mode, FSRS-5 & Offline Repositories | **MOCK ONLY** (Automated Suite) | 2026-12-07 06:47 AST | Verified in `flutter test --no-pub -j 1` (**`97/97` passed**), including `phase1_migration_and_storage_test.dart` (WAL enabled, `PRAGMA foreign_key_check` clean, schema migration preserves 100% user data), `repositories_and_backup_test.dart`, and `fsrs` unit/widget tests. |
