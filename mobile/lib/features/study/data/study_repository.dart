import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/outbox_helper.dart';
import '../../flashcards/data/flashcard_repository.dart';
import '../../flashcards/domain/flashcard_item.dart';
import '../../spaced_repetition/domain/fsrs_models.dart';
import '../../spaced_repetition/domain/spaced_repetition_engine.dart';

class StudyRepository {
  StudyRepository(
    this._db,
    this._flashcardRepository,
    this._fsrsEngine, {
    Uuid? uuid,
  }) : _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final FlashcardRepository _flashcardRepository;
  final SpacedRepetitionEngine _fsrsEngine;
  final Uuid _uuid;

  Future<List<FlashcardItem>> loadStudyCards({
    String? deckId,
    required bool dueOnly,
    String query = '',
    CardFilterStatus? filter,
    CardSortOrder? sort,
  }) async {
    final all = await _flashcardRepository
        .watchFlashcards(
          deckId: deckId,
          query: query,
          filter: filter ?? (dueOnly ? CardFilterStatus.due : CardFilterStatus.all),
          sort: sort ?? (dueOnly ? CardSortOrder.due : CardSortOrder.newest),
        )
        .first;
    return all;
  }

  Future<String> startSession({
    String? deckId,
    required String mode,
  }) async {
    final id = _uuid.v4();
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    // Uncategorized views pass an empty string sentinel; store SQL NULL so the FK constraint holds.
    final normalizedDeckId =
        (deckId == null || deckId.trim().isEmpty) ? null : deckId.trim();
    await _db.into(_db.studySessions).insert(
          StudySessionsCompanion.insert(
            id: id,
            deckId: Value(normalizedDeckId),
            mode: mode,
            startedAt: nowMs,
          ),
        );
    return id;
  }

  Future<void> endSession(String sessionId) async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    await (_db.update(_db.studySessions)..where((s) => s.id.equals(sessionId)))
        .write(
      StudySessionsCompanion(endedAt: Value(nowMs)),
    );
  }

  /// Applies [rating] via [SpacedRepetitionEngine], updates `fsrs_states`,
  /// appends an immutable `review_logs` row, updates `study_sessions`, and
  /// enqueues outbox events inside a single atomic transaction (FR-FSRS-01..06).
  Future<FsrsReviewOutcome> recordReview({
    required FlashcardItem card,
    required FsrsRating rating,
    required FsrsConfig config,
    String? sessionId,
  }) async {
    final now = DateTime.now().toUtc();
    final outcome = _fsrsEngine.review(
      current: card.fsrsState,
      rating: rating,
      now: now,
      config: config,
    );
    final nowMs = now.millisecondsSinceEpoch;
    final logId = _uuid.v4();
    final next = outcome.nextState;

    await _db.transaction(() async {
      final existingFsrs = await (_db.select(_db.fsrsStates)
            ..where((s) => s.cardId.equals(card.id)))
          .getSingleOrNull();
      final nextRev = (existingFsrs?.revision ?? 0) + 1;

      await _db.into(_db.fsrsStates).insertOnConflictUpdate(
            FsrsStatesCompanion.insert(
              cardId: card.id,
              state: Value(next.state.value),
              difficulty: Value(next.difficulty),
              stability: Value(next.stability),
              reps: Value(next.reps),
              lapses: Value(next.lapses),
              step: Value(next.step),
              dueAt: next.dueAt.millisecondsSinceEpoch,
              lastReviewAt: Value(nowMs),
              algorithmVersion: Value(next.algorithmVersion),
              parametersVersion: Value(next.parametersVersion),
              updatedAt: nowMs,
              revision: Value(nextRev),
            ),
          );

      await _db.into(_db.reviewLogs).insert(
            ReviewLogsCompanion.insert(
              id: logId,
              cardId: card.id,
              sessionId: Value(sessionId),
              rating: rating.value,
              stateBefore: outcome.stateBefore.value,
              stateAfter: next.state.value,
              reviewedAt: nowMs,
              elapsedDays: outcome.elapsedDays,
              scheduledDays: outcome.scheduledDays,
              stabilityAfter: next.stability,
              difficultyAfter: next.difficulty,
              algorithmVersion: next.algorithmVersion,
              parametersVersion: next.parametersVersion,
              createdAt: nowMs,
            ),
          );

      if (sessionId != null) {
        final sessionRow = await (_db.select(_db.studySessions)
              ..where((s) => s.id.equals(sessionId)))
            .getSingleOrNull();
        if (sessionRow != null) {
          final isCorrect = rating != FsrsRating.again ? 1 : 0;
          await (_db.update(_db.studySessions)
                ..where((s) => s.id.equals(sessionId)))
              .write(
            StudySessionsCompanion(
              cardsReviewed: Value(sessionRow.cardsReviewed + 1),
              correctCount: Value(sessionRow.correctCount + isCorrect),
            ),
          );
        }
      }

      await enqueueOutboxEvent(
        _db,
        uuid: _uuid,
        entityType: 'review_log',
        entityId: logId,
        operation: 'append',
        nowMs: nowMs,
        payload: {
          'id': logId,
          'card_id': card.id,
          'rating': rating.value,
          'reviewed_at': nowMs,
          'elapsed_days': outcome.elapsedDays,
          'scheduled_days': outcome.scheduledDays,
          'algorithm_version': next.algorithmVersion,
          'parameters_version': next.parametersVersion,
        },
      );

      await enqueueOutboxEvent(
        _db,
        uuid: _uuid,
        entityType: 'fsrs_state',
        entityId: card.id,
        operation: 'upsert',
        nowMs: nowMs,
        payload: {
          'card_id': card.id,
          'state': next.state.value,
          'difficulty': next.difficulty,
          'stability': next.stability,
          'due_at': next.dueAt.millisecondsSinceEpoch,
          'revision': nextRev,
        },
      );
    });

    return outcome;
  }
}
