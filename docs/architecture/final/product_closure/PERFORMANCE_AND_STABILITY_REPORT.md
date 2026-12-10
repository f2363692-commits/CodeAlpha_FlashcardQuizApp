# Performance and Stability Report
## Flashcard Quiz App — Release `1.2.0+3`

**Date:** 2026-12-08  
**Device Under Telemetry:** Samsung Galaxy S24 Ultra (`SM-S928B`, Android 17 / API 37, Impeller Vulkan backend)

---

## 1. Live Device Telemetry (`SM-S928B` / `R5CWC4KJJ2F`)

Measured after upgrading to `app-release.apk` (`1.2.0+3`) and navigating across all 5 primary tabs (`PID=10564`):

- **Rendering Backend:** `Impeller rendering backend (Vulkan)` (`android_context_vk_impeller.cc(62)`).
- **Cold Start (`am start -W`):** `Status: ok`, `WaitTime: 3037 ms` (first cold launch post-install).
- **Frame Timing (`dumpsys gfxinfo com.flashcardquiz.flashcard_quiz_app`):**
  - `50th percentile`: `5 ms`
  - `90th percentile`: `11 ms`
  - `95th percentile`: `11 ms`
  - `99th percentile`: `11 ms`
  - `Janky frames (legacy)`: `0 (0.00%)`
  - `Janky frames`: `1 (11.11%)` across `9` sampled transition frames during automated tab switching.
- **Memory Footprint (`dumpsys meminfo com.flashcardquiz.flashcard_quiz_app`):**
  - `TOTAL PSS`: `125,874 KB` (~`122.9 MB`)
  - `TOTAL RSS`: `246,968 KB` (~`241.2 MB`)
  - `Native Heap`: `16,248 KB`
  - `Dalvik Heap`: `2,604 KB`
- **Runtime Error Check (`logcat -d --pid=10564`):**
  - `0` `FATAL`, `0` `FlutterError`, `0` `RenderFlex` overflow exceptions, `0` `SQLiteException`, `0` `Unhandled Exception`.

---

## 2. Architectural Stability Safeguards

1. **Background Isolate Extraction:** `DocumentKnowledgeRepository.importAndExtractDocument` runs heavy file extraction via `_pipeline.extractInBackground(...)` so UI frames remain responsive.
2. **Re-Entrancy & Double-Tap Guards:** Action locks (`_isRating`, `_busyBackup`, `_busyImport`, `_busyAction`, `_busySourceAction`, `_creating`, `_submitting`) prevent duplicate database writes, duplicate chats/quizzes, and overlapping modal dialogs.
3. **Quiz Persistence Durability:** `QuizRunnerScreen` saves answers continuously and now flushes active `TextEditingController` inputs inside `PopScope.onPopInvokedWithResult` before navigating back.
4. **Database Durability:** SQLite Drift (`schemaVersion = 9`) with WAL mode and idempotent `PRAGMA table_info` migration guards preserves user data across app restarts and APK upgrades.
