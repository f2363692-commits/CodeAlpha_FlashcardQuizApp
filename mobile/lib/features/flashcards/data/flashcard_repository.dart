import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart' hide CardMediaItem;
import '../../../core/database/outbox_helper.dart';
import '../../../core/errors/app_exceptions.dart';
import '../../media/data/media_storage_service.dart';
import '../../spaced_repetition/domain/fsrs_models.dart';
import '../domain/flashcard_item.dart';

class FlashcardRepository {
  FlashcardRepository(
    this._db, {
    Uuid? uuid,
    MediaStorageService? mediaStorage,
    DateTime Function()? clock,
  })  : _uuid = uuid ?? const Uuid(),
        _mediaStorage = mediaStorage ?? MediaStorageService(),
        _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final Uuid _uuid;
  final MediaStorageService _mediaStorage;
  final DateTime Function() _clock;

  /// Watches flashcards with optional deck scope, search query, review-state
  /// filter, and sort order (FR-SEARCH-01..05).
  ///
  /// Pass [deckId] = `''` (empty string) to filter specifically for
  /// Uncategorized cards, `null` for All Decks, or a deck UUID for that deck.
  Stream<List<FlashcardItem>> watchFlashcards({
    String? deckId,
    String query = '',
    CardFilterStatus filter = CardFilterStatus.all,
    CardSortOrder sort = CardSortOrder.newest,
  }) {
    // React to changes across flashcards, decks, fsrs_states, and card_media
    // so deck renames, FSRS reviews, and media updates propagate live (DEF-005).
    final baseStream = _db.customSelect(
      'SELECT 1',
      readsFrom: {
        _db.flashcards,
        _db.decks,
        _db.fsrsStates,
        _db.cardMediaItems,
      },
    ).watch();

    return baseStream.asyncMap((_) async {
      final allDecks = await (_db.select(_db.decks)
            ..where((d) => d.deletedAt.isNull()))
          .get();
      final deckNameMap = {for (final d in allDecks) d.id: d.name};

      final cards = await (_db.select(_db.flashcards)
            ..where((c) => c.deletedAt.isNull()))
          .get();

      final fsrsRows = await _db.select(_db.fsrsStates).get();
      final fsrsMap = {for (final s in fsrsRows) s.cardId: s};

      final mediaRows = await (_db.select(_db.cardMediaItems)
            ..where((m) => m.deletedAt.isNull()))
          .get();
      final mediaByCard = <String, List<CardMediaItem>>{};
      for (final m in mediaRows) {
        mediaByCard.putIfAbsent(m.cardId, () => []).add(
              CardMediaItem(
                id: m.id,
                cardId: m.cardId,
                mediaType: MediaType.fromValue(m.mediaType),
                localPath: m.localPath,
                originalName: m.originalName,
                mimeType: m.mimeType,
                sizeBytes: m.sizeBytes,
                checksumSha256: m.checksumSha256,
                uploadStatus: m.uploadStatus,
                createdAt: DateTime.fromMillisecondsSinceEpoch(
                  m.createdAt,
                  isUtc: true,
                ),
              ),
            );
      }

      final nowLocal = _clock().toLocal();
      final nowUtc = nowLocal.toUtc();
      final startOfTodayUtc =
          DateTime(nowLocal.year, nowLocal.month, nowLocal.day).toUtc();
      final normalizedQuery = query.trim().toLowerCase();

      final items = <FlashcardItem>[];
      for (final card in cards) {
        if (deckId != null) {
          if (deckId.isEmpty && card.deckId != null) continue;
          if (deckId.isNotEmpty && card.deckId != deckId) continue;
        }

        if (normalizedQuery.isNotEmpty) {
          final matchesQuestion =
              card.question.toLowerCase().contains(normalizedQuery);
          final matchesAnswer =
              card.answer.toLowerCase().contains(normalizedQuery);
          if (!matchesQuestion && !matchesAnswer) continue;
        }

        final fsrsRow = fsrsMap[card.id];
        final fsrsState = fsrsRow == null
            ? FsrsScheduleState.initial(
                cardId: card.id,
                now: DateTime.fromMillisecondsSinceEpoch(
                  card.createdAt,
                  isUtc: true,
                ),
              )
            : FsrsScheduleState(
                cardId: fsrsRow.cardId,
                state: FsrsCardState.fromValue(fsrsRow.state),
                difficulty: fsrsRow.difficulty,
                stability: fsrsRow.stability,
                reps: fsrsRow.reps,
                lapses: fsrsRow.lapses,
                step: fsrsRow.step,
                dueAt: DateTime.fromMillisecondsSinceEpoch(
                  fsrsRow.dueAt,
                  isUtc: true,
                ),
                lastReviewAt: fsrsRow.lastReviewAt == null
                    ? null
                    : DateTime.fromMillisecondsSinceEpoch(
                        fsrsRow.lastReviewAt!,
                        isUtc: true,
                      ),
                algorithmVersion: fsrsRow.algorithmVersion,
                parametersVersion: fsrsRow.parametersVersion,
              );

        if (!_matchesFilter(fsrsState, filter, nowUtc, startOfTodayUtc)) {
          continue;
        }

        items.add(
          FlashcardItem(
            id: card.id,
            deckId: card.deckId,
            deckName: card.deckId == null ? null : deckNameMap[card.deckId],
            question: card.question,
            answer: card.answer,
            createdAt: DateTime.fromMillisecondsSinceEpoch(
              card.createdAt,
              isUtc: true,
            ),
            updatedAt: DateTime.fromMillisecondsSinceEpoch(
              card.updatedAt,
              isUtc: true,
            ),
            revision: card.revision,
            syncStatus: card.syncStatus,
            fsrsState: fsrsState,
            media: mediaByCard[card.id] ?? const [],
          ),
        );
      }

      _sortItems(items, sort);
      return items;
    });
  }

  /// Watches total active card count for quick badges.
  Stream<int> watchActiveCardCount() {
    final query = _db.customSelect(
      'SELECT COUNT(*) AS cnt FROM flashcards WHERE deleted_at IS NULL',
      readsFrom: {_db.flashcards},
    );
    return query.watchSingle().map((r) => r.read<int>('cnt'));
  }

  Future<FlashcardItem?> getById(String id) async {
    final cards = await watchFlashcards().first;
    for (final c in cards) {
      if (c.id == id) return c;
    }
    return null;
  }

  Future<String> createFlashcard({
    required String question,
    required String answer,
    String? deckId,
    List<StagedMediaFile> attachments = const [],
  }) async {
    final trimmedQ = question.trim();
    final trimmedA = answer.trim();
    if (trimmedQ.isEmpty) {
      throw const ValidationException('Question cannot be empty.');
    }
    if (trimmedA.isEmpty) {
      throw const ValidationException('Answer cannot be empty.');
    }

    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final cardId = _uuid.v4();
    final normalizedDeckId =
        (deckId == null || deckId.trim().isEmpty) ? null : deckId.trim();

    await _db.transaction(() async {
      await _db.into(_db.flashcards).insert(
            FlashcardsCompanion.insert(
              id: cardId,
              deckId: Value(normalizedDeckId),
              question: trimmedQ,
              answer: trimmedA,
              createdAt: nowMs,
              updatedAt: nowMs,
              syncStatus: const Value('pending'),
            ),
          );

      await _db.into(_db.fsrsStates).insert(
            FsrsStatesCompanion.insert(
              cardId: cardId,
              dueAt: nowMs,
              updatedAt: nowMs,
            ),
          );

      for (final file in attachments) {
        final mediaId = _uuid.v4();
        await _db.into(_db.cardMediaItems).insert(
              CardMediaItemsCompanion.insert(
                id: mediaId,
                cardId: cardId,
                mediaType: file.mediaType.value,
                localPath: file.localPath,
                originalName: file.originalName,
                mimeType: file.mimeType,
                sizeBytes: file.sizeBytes,
                checksumSha256: Value(file.checksumSha256),
                createdAt: nowMs,
              ),
            );
      }

      await enqueueOutboxEvent(
        _db,
        uuid: _uuid,
        entityType: 'flashcard',
        entityId: cardId,
        operation: 'upsert',
        nowMs: nowMs,
        payload: {
          'id': cardId,
          'deck_id': normalizedDeckId,
          'question': trimmedQ,
          'answer': trimmedA,
          'revision': 1,
          'updated_at': nowMs,
        },
      );
    });

    return cardId;
  }

  Future<void> updateFlashcard({
    required String id,
    required String question,
    required String answer,
    String? deckId,
    List<StagedMediaFile> newAttachments = const [],
    List<String> removedMediaIds = const [],
  }) async {
    final trimmedQ = question.trim();
    final trimmedA = answer.trim();
    if (trimmedQ.isEmpty) {
      throw const ValidationException('Question cannot be empty.');
    }
    if (trimmedA.isEmpty) {
      throw const ValidationException('Answer cannot be empty.');
    }

    final existing = await (_db.select(_db.flashcards)
          ..where((c) => c.id.equals(id) & c.deletedAt.isNull()))
        .getSingleOrNull();
    if (existing == null) {
      throw const StorageException('Flashcard not found.');
    }

    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final nextRev = existing.revision + 1;
    final normalizedDeckId =
        (deckId == null || deckId.trim().isEmpty) ? null : deckId.trim();
    final pathsToDelete = <String>[];

    await _db.transaction(() async {
      await (_db.update(_db.flashcards)..where((c) => c.id.equals(id))).write(
        FlashcardsCompanion(
          deckId: Value(normalizedDeckId),
          question: Value(trimmedQ),
          answer: Value(trimmedA),
          updatedAt: Value(nowMs),
          revision: Value(nextRev),
          syncStatus: const Value('pending'),
        ),
      );

      for (final mediaId in removedMediaIds) {
        final mediaRow = await (_db.select(_db.cardMediaItems)
              ..where((m) => m.id.equals(mediaId)))
            .getSingleOrNull();
        if (mediaRow != null) {
          pathsToDelete.add(mediaRow.localPath);
          await (_db.update(_db.cardMediaItems)
                ..where((m) => m.id.equals(mediaId)))
              .write(
            CardMediaItemsCompanion(deletedAt: Value(nowMs)),
          );
        }
      }

      for (final file in newAttachments) {
        await _db.into(_db.cardMediaItems).insert(
              CardMediaItemsCompanion.insert(
                id: _uuid.v4(),
                cardId: id,
                mediaType: file.mediaType.value,
                localPath: file.localPath,
                originalName: file.originalName,
                mimeType: file.mimeType,
                sizeBytes: file.sizeBytes,
                checksumSha256: Value(file.checksumSha256),
                createdAt: nowMs,
              ),
            );
      }

      await enqueueOutboxEvent(
        _db,
        uuid: _uuid,
        entityType: 'flashcard',
        entityId: id,
        operation: 'upsert',
        nowMs: nowMs,
        payload: {
          'id': id,
          'deck_id': normalizedDeckId,
          'question': trimmedQ,
          'answer': trimmedA,
          'revision': nextRev,
          'updated_at': nowMs,
        },
      );
    });

    for (final path in pathsToDelete) {
      await _mediaStorage.deleteLocalFileIfExists(path);
    }
  }

  Future<void> moveFlashcardToDeck({
    required String cardId,
    required String? deckId,
  }) async {
    final existing = await (_db.select(_db.flashcards)
          ..where((c) => c.id.equals(cardId) & c.deletedAt.isNull()))
        .getSingleOrNull();
    if (existing == null) return;

    await updateFlashcard(
      id: cardId,
      question: existing.question,
      answer: existing.answer,
      deckId: deckId,
    );
  }

  Future<void> deleteFlashcard(String id) async {
    final existing = await (_db.select(_db.flashcards)
          ..where((c) => c.id.equals(id) & c.deletedAt.isNull()))
        .getSingleOrNull();
    if (existing == null) return;

    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final nextRev = existing.revision + 1;
    final pathsToDelete = <String>[];

    await _db.transaction(() async {
      final mediaRows = await (_db.select(_db.cardMediaItems)
            ..where((m) => m.cardId.equals(id) & m.deletedAt.isNull()))
          .get();
      for (final mediaRow in mediaRows) {
        pathsToDelete.add(mediaRow.localPath);
        await (_db.update(_db.cardMediaItems)
              ..where((m) => m.id.equals(mediaRow.id)))
            .write(
          CardMediaItemsCompanion(deletedAt: Value(nowMs)),
        );
      }

      await (_db.update(_db.flashcards)..where((c) => c.id.equals(id))).write(
        FlashcardsCompanion(
          deletedAt: Value(nowMs),
          updatedAt: Value(nowMs),
          revision: Value(nextRev),
          syncStatus: const Value('pending'),
        ),
      );

      await enqueueOutboxEvent(
        _db,
        uuid: _uuid,
        entityType: 'flashcard',
        entityId: id,
        operation: 'delete',
        nowMs: nowMs,
        payload: {
          'id': id,
          'deleted_at': nowMs,
          'revision': nextRev,
        },
      );
    });

    for (final path in pathsToDelete) {
      await _mediaStorage.deleteLocalFileIfExists(path);
    }
  }

  bool _matchesFilter(
    FsrsScheduleState state,
    CardFilterStatus filter,
    DateTime nowUtc,
    DateTime startOfTodayUtc,
  ) {
    switch (filter) {
      case CardFilterStatus.all:
        return true;
      case CardFilterStatus.newCard:
        return state.state == FsrsCardState.newCard;
      case CardFilterStatus.due:
        return !state.dueAt.isAfter(nowUtc);
      case CardFilterStatus.overdue:
        return state.state != FsrsCardState.newCard &&
            state.dueAt.isBefore(startOfTodayUtc);
      case CardFilterStatus.learning:
        return state.state == FsrsCardState.learning ||
            state.state == FsrsCardState.relearning;
    }
  }

  void _sortItems(List<FlashcardItem> items, CardSortOrder sort) {
    switch (sort) {
      case CardSortOrder.newest:
        items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      case CardSortOrder.oldest:
        items.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      case CardSortOrder.updated:
        items.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      case CardSortOrder.due:
        items.sort((a, b) => a.fsrsState.dueAt.compareTo(b.fsrsState.dueAt));
      case CardSortOrder.alphabetical:
        items.sort(
          (a, b) =>
              a.question.toLowerCase().compareTo(b.question.toLowerCase()),
        );
    }
  }
}
