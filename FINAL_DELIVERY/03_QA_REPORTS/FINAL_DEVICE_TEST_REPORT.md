# Final Physical Device Test Report

- **Target Device:** Samsung Galaxy S24 Ultra (`SM-S928B`, Serial `R5CWC4KJJ2F`)
- **Android Version / Display:** Android `17` (API `37`), `1440x3120` @ `120.0Hz`, Impeller Vulkan
- **App Package:** `com.flashcardquiz.flashcard_quiz_app` (`1.0.0+1`)

## Build & Installation Verification
| Check | Scope | Status | Evidence & Notes |
|---|---|---|---|
| Production Release APK Install & Run | Signed Release binary | **BLOCKED — RELEASE KEY REQUIRED** | Could not build signed release APK without production keystore (`build.gradle.kts` blocked debug fallback). |
| Debug APK Install & Cold Start | Reference verification APK | **PASS** | `adb -s R5CWC4KJJ2F install -r app-debug.apk` succeeded; cold start on Impeller Vulkan clean; zero exceptions in `logcat`. |
| Profile Build Performance (`FND-007`) | Real hardware `--profile` trace | **PASS** | `Canvas::saveLayer` dropped `1600 -> 556` (`-65.25%`); `RASTER` avg `3.00ms`, `98.41%` <= `8.33ms`. |

## Feature & Hardware Scope Status

| Area | Automated / Unit Status | Physical Device Manual E2E Status | Notes |
|---|---|---|---|
| Flashcards CRUD & Study (`Show Answer`, `Previous`/`Next`, Search) | **PASS** (`app_widget_test`, `ui_skeleton_and_theme_test`) | **PARTIAL (`StudyHome` verified live; full E2E interactive sequence `NOT VERIFIED`)** | `StudyHome` verified rendering real SQLite card (`ماذا اسمك`) in `sm_s928b_ar_rtl_dark_home.png` without `Pending Sync`; interactive session paused when device auto-locked (`mDreamingLockscreen=true`). |
| Decks CRUD & Uncategorized migration | **PASS** (`repositories_and_backup_test`, `regression_coverage_test`) | **PARTIAL (`Decks` stats visible; interactive E2E `NOT VERIFIED`)** | Automated SQLite & dialog tests verified; phone auto-lock stopped live `adb` flow before dialog input. |
| FSRS-5 & Statistics (`0` tick baseline) | **PASS** (`fsrs5_engine_test`, `regression_coverage_test`) | **PASS (Statistics UI inspected live)** | `sm_s928b_ar_rtl_dark_stats.png` confirms live SQLite metrics (`1` card, `1` deck, `0` overdue) and crisp `0 1 2 3 4` Y-axis ticks on `SM-S928B`. |
| Offline-First Persistence across restarts | **PASS** (`repositories_and_backup_test`) | **PASS (observed SQLite card persisted across reinstall/relaunch)** | App data (`ماذا اسمك`) persisted cleanly across `--profile` -> `--debug` reinstall & cold restart with zero backend/Firebase. |
| Audio `.mp3` Hardware E2E | **PASS** (MIME/magic-byte validation & missing-file fallback unit/widget tests) | **NOT VERIFIED** | Real `.mp3` files detected in `/storage/emulated/0/Music/` and `STREAM_MUSIC` active on `SM-S928B`, but SAF UI picker & playback flow blocked by device screen lock (`mDreamingLockscreen=true`). |
| Backup / Restore (JSON/ZIP) | **PASS** (`repositories_and_backup_test` — SHA-256, path traversal, corrupt rejection) | **NOT VERIFIED** | Live SAF file export/import flow on phone not executed due to device screen lock. |
| Google Drive AppData OAuth 2.0 | **PASS** (`google_drive_backup_service_test` mocked error wrapping) | **NOT VERIFIED — OAUTH CONFIGURATION REQUIRED** | No Google Cloud Android OAuth 2.0 client ID configured for debug/release SHA-1. |
