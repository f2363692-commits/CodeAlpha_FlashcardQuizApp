import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/outbox_helper.dart';
import '../../../core/errors/app_exceptions.dart';
import '../domain/deck_item.dart';

class DeckRepository {
  DeckRepository(this._db, {Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final Uuid _uuid;

  /// One-shot read of all active decks with real card & due counts.
  Future<List<DeckItem>> listDecks() async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final rows = await _db.customSelect(
      '''
      SELECT
        d.id,
        d.name,
        d.description,
        d.color_value,
        d.created_at,
        d.updated_at,
        d.revision,
        d.sync_status,
        COUNT(f.id) AS card_count,
        SUM(
          CASE
            WHEN f.id IS NOT NULL AND fs.state IS NOT NULL AND fs.due_at <= ?
            THEN 1 ELSE 0
          END
        ) AS due_count
      FROM decks d
      LEFT JOIN flashcards f
        ON f.deck_id = d.id AND f.deleted_at IS NULL
      LEFT JOIN fsrs_states fs
        ON fs.card_id = f.id
      WHERE d.deleted_at IS NULL
      GROUP BY d.id
      ORDER BY d.updated_at DESC
      ''',
      variables: [Variable.withInt(nowMs)],
    ).get();

    return rows
        .map(
          (r) => DeckItem(
            id: r.read<String>('id'),
            name: r.read<String>('name'),
            description: r.read<String>('description'),
            colorValue: r.read<int>('color_value'),
            cardCount: r.read<int>('card_count'),
            dueCount: r.read<int?>('due_count') ?? 0,
            createdAt: DateTime.fromMillisecondsSinceEpoch(
              r.read<int>('created_at'),
              isUtc: true,
            ),
            updatedAt: DateTime.fromMillisecondsSinceEpoch(
              r.read<int>('updated_at'),
              isUtc: true,
            ),
            revision: r.read<int>('revision'),
            syncStatus: r.read<String>('sync_status'),
          ),
        )
        .toList();
  }

  /// Watches all active decks along with their real card counts and due counts
  /// computed against current UTC time on every emission (FR-DECK-06, DEF-005).
  Stream<List<DeckItem>> watchDecks() {
    final trigger = _db.customSelect(
      'SELECT 1',
      readsFrom: {_db.decks, _db.flashcards, _db.fsrsStates},
    );

    return trigger.watch().asyncMap((_) async {
      final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      final rows = await _db.customSelect(
        '''
        SELECT
          d.id,
          d.name,
          d.description,
          d.color_value,
          d.created_at,
          d.updated_at,
          d.revision,
          d.sync_status,
          COUNT(f.id) AS card_count,
          SUM(
            CASE
              WHEN f.id IS NOT NULL AND fs.state IS NOT NULL AND fs.due_at <= ?
              THEN 1 ELSE 0
            END
          ) AS due_count
        FROM decks d
        LEFT JOIN flashcards f
          ON f.deck_id = d.id AND f.deleted_at IS NULL
        LEFT JOIN fsrs_states fs
          ON fs.card_id = f.id
        WHERE d.deleted_at IS NULL
        GROUP BY d.id
        ORDER BY d.updated_at DESC
        ''',
        variables: [Variable.withInt(nowMs)],
      ).get();

      return rows
          .map(
            (r) => DeckItem(
              id: r.read<String>('id'),
              name: r.read<String>('name'),
              description: r.read<String>('description'),
              colorValue: r.read<int>('color_value'),
              cardCount: r.read<int>('card_count'),
              dueCount: r.read<int?>('due_count') ?? 0,
              createdAt: DateTime.fromMillisecondsSinceEpoch(
                r.read<int>('created_at'),
                isUtc: true,
              ),
              updatedAt: DateTime.fromMillisecondsSinceEpoch(
                r.read<int>('updated_at'),
                isUtc: true,
              ),
              revision: r.read<int>('revision'),
              syncStatus: r.read<String>('sync_status'),
            ),
          )
          .toList();
    });
  }

  /// Watches the count of active cards that do not belong to any deck.
  Stream<int> watchUncategorizedCardCount() {
    final query = _db.customSelect(
      'SELECT COUNT(*) AS cnt FROM flashcards '
      'WHERE deleted_at IS NULL AND deck_id IS NULL',
      readsFrom: {_db.flashcards},
    );
    return query.watchSingle().map((r) => r.read<int>('cnt'));
  }

  /// Watches the count of due uncategorized cards against current UTC time.
  Stream<int> watchUncategorizedDueCount() {
    final trigger = _db.customSelect(
      'SELECT 1',
      readsFrom: {_db.flashcards, _db.fsrsStates},
    );
    return trigger.watch().asyncMap((_) async {
      final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      final row = await _db.customSelect(
        '''
        SELECT COUNT(*) AS cnt
        FROM flashcards f
        INNER JOIN fsrs_states fs ON fs.card_id = f.id
        WHERE f.deleted_at IS NULL
          AND f.deck_id IS NULL
          AND fs.due_at <= ?
        ''',
        variables: [Variable.withInt(nowMs)],
      ).getSingle();
      return row.read<int>('cnt');
    });
  }

  Future<String> createDeck({
    required String name,
    String description = '',
    int colorValue = 0xFF1E5AA8,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw const ValidationException('Deck name cannot be empty.');
    }

    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final id = _uuid.v4();
    final trimmedDesc = description.trim();

    await _db.transaction(() async {
      await _db.into(_db.decks).insert(
            DecksCompanion.insert(
              id: id,
              name: trimmedName,
              description: Value(trimmedDesc),
              colorValue: Value(colorValue),
              createdAt: nowMs,
              updatedAt: nowMs,
              syncStatus: const Value('pending'),
            ),
          );

      await enqueueOutboxEvent(
        _db,
        uuid: _uuid,
        entityType: 'deck',
        entityId: id,
        operation: 'upsert',
        nowMs: nowMs,
        payload: {
          'id': id,
          'name': trimmedName,
          'description': trimmedDesc,
          'color_value': colorValue,
          'revision': 1,
          'updated_at': nowMs,
        },
      );
    });

    return id;
  }

  Future<void> updateDeck({
    required String id,
    required String name,
    String description = '',
    int? colorValue,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw const ValidationException('Deck name cannot be empty.');
    }

    final existing = await (_db.select(_db.decks)
          ..where((d) => d.id.equals(id) & d.deletedAt.isNull()))
        .getSingleOrNull();
    if (existing == null) {
      throw const StorageException('Deck not found.');
    }

    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final nextRev = existing.revision + 1;
    final trimmedDesc = description.trim();
    final nextColor = colorValue ?? existing.colorValue;

    await _db.transaction(() async {
      await (_db.update(_db.decks)..where((d) => d.id.equals(id))).write(
        DecksCompanion(
          name: Value(trimmedName),
          description: Value(trimmedDesc),
          colorValue: Value(nextColor),
          updatedAt: Value(nowMs),
          revision: Value(nextRev),
          syncStatus: const Value('pending'),
        ),
      );

      await enqueueOutboxEvent(
        _db,
        uuid: _uuid,
        entityType: 'deck',
        entityId: id,
        operation: 'upsert',
        nowMs: nowMs,
        payload: {
          'id': id,
          'name': trimmedName,
          'description': trimmedDesc,
          'color_value': nextColor,
          'revision': nextRev,
          'updated_at': nowMs,
        },
      );
    });
  }

  /// Soft-deletes the deck and moves its cards to Uncategorized (`deckId = null`)
  /// per BR-05 so flashcards are never lost on deck deletion.
  Future<void> deleteDeck(String id) async {
    final existing = await (_db.select(_db.decks)
          ..where((d) => d.id.equals(id) & d.deletedAt.isNull()))
        .getSingleOrNull();
    if (existing == null) return;

    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final nextDeckRev = existing.revision + 1;

    await _db.transaction(() async {
      final affectedCards = await (_db.select(_db.flashcards)
            ..where((c) => c.deckId.equals(id) & c.deletedAt.isNull()))
          .get();

      for (final card in affectedCards) {
        final nextCardRev = card.revision + 1;
        await (_db.update(_db.flashcards)..where((c) => c.id.equals(card.id)))
            .write(
          FlashcardsCompanion(
            deckId: const Value(null),
            updatedAt: Value(nowMs),
            revision: Value(nextCardRev),
            syncStatus: const Value('pending'),
          ),
        );

        await enqueueOutboxEvent(
          _db,
          uuid: _uuid,
          entityType: 'flashcard',
          entityId: card.id,
          operation: 'upsert',
          nowMs: nowMs,
          payload: {
            'id': card.id,
            'deck_id': null,
            'question': card.question,
            'answer': card.answer,
            'revision': nextCardRev,
            'updated_at': nowMs,
          },
        );
      }

      await (_db.update(_db.decks)..where((d) => d.id.equals(id))).write(
        DecksCompanion(
          deletedAt: Value(nowMs),
          updatedAt: Value(nowMs),
          revision: Value(nextDeckRev),
          syncStatus: const Value('pending'),
        ),
      );

      await enqueueOutboxEvent(
        _db,
        uuid: _uuid,
        entityType: 'deck',
        entityId: id,
        operation: 'delete',
        nowMs: nowMs,
        payload: {
          'id': id,
          'deleted_at': nowMs,
          'revision': nextDeckRev,
        },
      );
    });
  }
}
