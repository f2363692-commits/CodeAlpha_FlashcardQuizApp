import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';

enum AiJobErrorCategory {
  transient('transient'),
  permanent('permanent'),
  cancelled('cancelled'),
  validation('validation');

  const AiJobErrorCategory(this.value);
  final String value;
}

class AiJobStepException implements Exception {
  const AiJobStepException(
    this.message, {
    this.category = AiJobErrorCategory.transient,
  });

  final String message;
  final AiJobErrorCategory category;

  @override
  String toString() => 'AiJobStepException(${category.value}): $message';
}

class AiJobProgressSnapshot {
  const AiJobProgressSnapshot({
    required this.job,
    required this.items,
  });

  final AiJob job;
  final List<AiJobItem> items;

  double get progressFraction =>
      job.totalSteps == 0 ? 0.0 : job.completedSteps / job.totalSteps;

  int get failedCount => items.where((i) => i.status == 'failed').length;
  int get pendingCount => items.where((i) => i.status == 'pending').length;
}

typedef AiJobStepExecutor = Future<Map<String, Object?>> Function(
  AiJob job,
  AiJobItem item,
);

/// Persistent local AI Processing Job Manager (Phase 2 — zero live AI providers).
///
/// Guarantees:
/// - Idempotent job & item creation via `idempotencyKey`.
/// - Persistent job & item states in SQLite (`ai_jobs` & `ai_job_items`).
/// - Pause, Resume, Cancel, Retry Failed Items, and Crash/Restart Recovery.
/// - Zero duplicate execution of previously `completed` items.
class AiJobManager {
  AiJobManager(this._db, {Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final Uuid _uuid;

  final Set<String> _pauseRequested = <String>{};
  final Set<String> _cancelRequested = <String>{};

  /// Idempotently creates a job and its ordered step items.
  /// If a job with the same [idempotencyKey] already exists, returns its ID
  /// without duplicating rows.
  Future<String> createJob({
    required String jobType,
    required String idempotencyKey,
    String? documentId,
    Map<String, Object?>? params,
    required List<String?> chunkIds,
  }) async {
    final existing = await (_db.select(_db.aiJobs)
          ..where((j) => j.idempotencyKey.equals(idempotencyKey)))
        .getSingleOrNull();
    if (existing != null) {
      return existing.id;
    }

    final jobId = _uuid.v4();
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;

    await _db.transaction(() async {
      await _db.into(_db.aiJobs).insert(
            AiJobsCompanion.insert(
              id: jobId,
              jobType: jobType,
              documentId: Value(documentId),
              paramsJson: Value(params == null ? null : jsonEncode(params)),
              status: const Value('queued'),
              currentStage: const Value('queued'),
              totalSteps: Value(chunkIds.length),
              completedSteps: const Value(0),
              idempotencyKey: idempotencyKey,
              createdAt: nowMs,
              updatedAt: nowMs,
            ),
          );

      for (var i = 0; i < chunkIds.length; i++) {
        final chunkId = chunkIds[i];
        final stepKey = '$idempotencyKey::step_$i::${chunkId ?? 'none'}';
        await _db.into(_db.aiJobItems).insert(
              AiJobItemsCompanion.insert(
                id: _uuid.v4(),
                jobId: jobId,
                chunkId: Value(chunkId),
                stepOrder: i,
                status: const Value('pending'),
                attemptCount: const Value(0),
                idempotencyKey: stepKey,
                updatedAt: nowMs,
              ),
            );
      }
    });

    return jobId;
  }

  /// Recovers interrupted jobs left in `'running'` state after an app restart
  /// or crash: resets stale `'running'` items back to `'pending'` and jobs to
  /// `'queued'`, while preserving ALL `'completed'` items and their `resultJson`.
  Future<int> recoverInterruptedJobs() async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    return _db.transaction(() async {
      final runningJobs = await (_db.select(_db.aiJobs)
            ..where((j) => j.status.equals('running')))
          .get();

      for (final job in runningJobs) {
        await (_db.update(_db.aiJobItems)
              ..where(
                (i) => i.jobId.equals(job.id) & i.status.equals('running'),
              ))
            .write(
          AiJobItemsCompanion(
            status: const Value('pending'),
            updatedAt: Value(nowMs),
          ),
        );

        final completedCount = (await (_db.select(_db.aiJobItems)
                  ..where(
                    (i) =>
                        i.jobId.equals(job.id) & i.status.equals('completed'),
                  ))
                .get())
            .length;

        await (_db.update(_db.aiJobs)..where((j) => j.id.equals(job.id))).write(
          AiJobsCompanion(
            status: const Value('queued'),
            currentStage: const Value('recovered_pending_resume'),
            completedSteps: Value(completedCount),
            updatedAt: Value(nowMs),
          ),
        );
      }
      return runningJobs.length;
    });
  }

  Future<void> requestPause(String jobId) async {
    _pauseRequested.add(jobId);
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    await (_db.update(_db.aiJobs)
          ..where((j) => j.id.equals(jobId) & j.status.isIn(['queued', 'running'])))
        .write(
      AiJobsCompanion(
        status: const Value('paused'),
        currentStage: const Value('paused'),
        updatedAt: Value(nowMs),
      ),
    );
  }

  Future<void> requestCancel(String jobId) async {
    _cancelRequested.add(jobId);
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    await _db.transaction(() async {
      await (_db.update(_db.aiJobItems)
            ..where(
              (i) =>
                  i.jobId.equals(jobId) &
                  i.status.isIn(['pending', 'running', 'failed']),
            ))
          .write(
        AiJobItemsCompanion(
          status: const Value('cancelled'),
          errorCategory: Value(AiJobErrorCategory.cancelled.value),
          updatedAt: Value(nowMs),
        ),
      );
      await (_db.update(_db.aiJobs)..where((j) => j.id.equals(jobId))).write(
        AiJobsCompanion(
          status: const Value('cancelled'),
          currentStage: const Value('cancelled'),
          errorCategory: Value(AiJobErrorCategory.cancelled.value),
          updatedAt: Value(nowMs),
        ),
      );
    });
  }

  /// Resets only `'failed'` items back to `'pending'` and marks the job `'queued'`.
  /// Never touches already `'completed'` items.
  Future<int> prepareRetryFailedItems(String jobId) async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    return _db.transaction(() async {
      final failedItems = await (_db.select(_db.aiJobItems)
            ..where((i) => i.jobId.equals(jobId) & i.status.equals('failed')))
          .get();
      if (failedItems.isEmpty) return 0;

      await (_db.update(_db.aiJobItems)
            ..where((i) => i.jobId.equals(jobId) & i.status.equals('failed')))
          .write(
        AiJobItemsCompanion(
          status: const Value('pending'),
          errorCategory: const Value(null),
          errorMessage: const Value(null),
          updatedAt: Value(nowMs),
        ),
      );
      await (_db.update(_db.aiJobs)..where((j) => j.id.equals(jobId))).write(
        AiJobsCompanion(
          status: const Value('queued'),
          currentStage: const Value('retrying_failed'),
          errorCategory: const Value(null),
          lastError: const Value(null),
          updatedAt: Value(nowMs),
        ),
      );
      return failedItems.length;
    });
  }

  /// Executes (or resumes) a job sequentially over its ordered items.
  ///
  /// Strictly skips any item whose status is already `'completed'`, guaranteeing
  /// idempotency and zero duplicate execution across restarts or retries.
  Future<AiJobProgressSnapshot> runJob(
    String jobId,
    AiJobStepExecutor executor,
  ) async {
    _pauseRequested.remove(jobId);
    _cancelRequested.remove(jobId);

    final job = await (_db.select(_db.aiJobs)
          ..where((j) => j.id.equals(jobId)))
        .getSingle();
    if (job.status == 'completed' || job.status == 'cancelled') {
      return getProgress(jobId);
    }

    await _updateJobStatus(jobId, status: 'running', stage: 'processing');

    final items = await (_db.select(_db.aiJobItems)
          ..where((i) => i.jobId.equals(jobId))
          ..orderBy([(i) => OrderingTerm.asc(i.stepOrder)]))
        .get();

    var completedCount = items.where((i) => i.status == 'completed').length;
    var hadFailure = false;
    String? lastErr;
    String? lastErrCat;

    for (final item in items) {
      if (item.status == 'completed') {
        continue; // Idempotency guard: never re-execute completed steps.
      }
      if (_cancelRequested.contains(jobId)) {
        await requestCancel(jobId);
        return getProgress(jobId);
      }
      if (_pauseRequested.contains(jobId)) {
        await _updateJobStatus(
          jobId,
          status: 'paused',
          stage: 'paused',
          completedSteps: completedCount,
        );
        return getProgress(jobId);
      }

      final startMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      await (_db.update(_db.aiJobItems)..where((i) => i.id.equals(item.id)))
          .write(
        AiJobItemsCompanion(
          status: const Value('running'),
          attemptCount: Value(item.attemptCount + 1),
          updatedAt: Value(startMs),
        ),
      );

      try {
        final refreshedJob = await (_db.select(_db.aiJobs)
              ..where((j) => j.id.equals(jobId)))
            .getSingle();
        final result = await executor(refreshedJob, item);
        final doneMs = DateTime.now().toUtc().millisecondsSinceEpoch;

        await _db.transaction(() async {
          await (_db.update(_db.aiJobItems)..where((i) => i.id.equals(item.id)))
              .write(
            AiJobItemsCompanion(
              status: const Value('completed'),
              resultJson: Value(jsonEncode(result)),
              errorCategory: const Value(null),
              errorMessage: const Value(null),
              updatedAt: Value(doneMs),
            ),
          );
          completedCount++;
          await (_db.update(_db.aiJobs)..where((j) => j.id.equals(jobId))).write(
            AiJobsCompanion(
              completedSteps: Value(completedCount),
              currentStage: Value('step_${item.stepOrder + 1}_done'),
              updatedAt: Value(doneMs),
            ),
          );
        });
      } catch (e) {
        final failMs = DateTime.now().toUtc().millisecondsSinceEpoch;
        final category = e is AiJobStepException
            ? e.category.value
            : AiJobErrorCategory.transient.value;
        final message = e is AiJobStepException ? e.message : e.toString();
        hadFailure = true;
        lastErr = message;
        lastErrCat = category;

        await (_db.update(_db.aiJobItems)..where((i) => i.id.equals(item.id)))
            .write(
          AiJobItemsCompanion(
            status: const Value('failed'),
            errorCategory: Value(category),
            errorMessage: Value(message),
            updatedAt: Value(failMs),
          ),
        );
      }
    }

    if (_cancelRequested.contains(jobId)) {
      await requestCancel(jobId);
    } else if (_pauseRequested.contains(jobId)) {
      await _updateJobStatus(
        jobId,
        status: 'paused',
        stage: 'paused',
        completedSteps: completedCount,
      );
    } else if (hadFailure) {
      await _updateJobStatus(
        jobId,
        status: 'failed',
        stage: 'completed_with_failures',
        completedSteps: completedCount,
        errorCategory: lastErrCat,
        lastError: lastErr,
      );
    } else {
      await _updateJobStatus(
        jobId,
        status: 'completed',
        stage: 'completed',
        completedSteps: completedCount,
      );
    }

    return getProgress(jobId);
  }

  Future<AiJobProgressSnapshot> getProgress(String jobId) async {
    final job = await (_db.select(_db.aiJobs)
          ..where((j) => j.id.equals(jobId)))
        .getSingle();
    final items = await (_db.select(_db.aiJobItems)
          ..where((i) => i.jobId.equals(jobId))
          ..orderBy([(i) => OrderingTerm.asc(i.stepOrder)]))
        .get();
    return AiJobProgressSnapshot(job: job, items: items);
  }

  Future<void> _updateJobStatus(
    String jobId, {
    required String status,
    required String stage,
    int? completedSteps,
    String? errorCategory,
    String? lastError,
  }) async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    await (_db.update(_db.aiJobs)..where((j) => j.id.equals(jobId))).write(
      AiJobsCompanion(
        status: Value(status),
        currentStage: Value(stage),
        completedSteps:
            completedSteps != null ? Value(completedSteps) : const Value.absent(),
        errorCategory: Value(errorCategory),
        lastError: Value(lastError),
        updatedAt: Value(nowMs),
      ),
    );
  }
}
