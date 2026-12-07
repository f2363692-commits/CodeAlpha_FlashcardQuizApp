# PHASE 2 — AI JOB MANAGER REPORT (LOCAL ORCHESTRATION)

- **Implementation:** [`mobile/lib/features/ai_jobs/data/ai_job_manager.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/ai_jobs/data/ai_job_manager.dart)
- **Database Tables:** `ai_jobs` & `ai_job_items` (`AppDatabase schemaVersion = 4`)
- **Provider:** `aiJobManagerProvider` in [`providers.dart`](file:///E:/Flashcard%20Quiz%20App/mobile/lib/app/providers.dart)
- **Phase 2 Scope Compliance:** Zero live AI providers, zero network calls, zero API keys.

## Verified Capabilities (`phase2_coverage_search_and_jobs_test.dart`)
1. **Idempotent Job Creation:** Calling `createJob` twice with the same `idempotencyKey` returns the existing `jobId` without duplicating `ai_jobs` or `ai_job_items` rows.
2. **Error Classification & Targeted Retry:** Transient step failure marks only the failing item `'failed'` (`errorCategory: 'transient'`); `prepareRetryFailedItems(jobId)` resets ONLY failed items to `'pending'`, and `runJob` re-executes ONLY step `1` (**`0` duplicate executions of already-completed steps `0, 2, 3`**).
3. **Crash / App-Restart Recovery:** Simulated crash with job + step `1` stuck in `'running'` and step `0` `'completed'` (`resultJson` saved) -> `recoverInterruptedJobs()` recovers the job (`1` job recovered) -> `runJob` executes ONLY step `1` (`resumedSteps == [1]`), preserving step `0`'s persisted result.
4. **Pause & Cancel:** `requestPause` transitions active jobs to `'paused'`; `requestCancel` transitions all non-completed items and job to `'cancelled'` with `errorCategory: 'cancelled'`.
5. **Document Reference Integrity & Cleanup:** `ai_jobs.document_id` and `ai_job_items.chunk_id` reference `documents` / `document_chunks` via `ON DELETE CASCADE`; `SyncDiagnosticsRepository.clearAllLocalData()` cleanly empties `ai_job_items` and `ai_jobs` with `0` FK violations.
