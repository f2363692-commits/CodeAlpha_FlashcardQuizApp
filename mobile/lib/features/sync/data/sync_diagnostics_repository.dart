import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/database/app_database.dart';
import '../../media/data/media_storage_service.dart';

class OutboxEntrySummary {
  const OutboxEntrySummary({
    required this.id,
    required this.entityType,
    required this.entityId,
    required this.operation,
    required this.status,
    required this.attemptCount,
    required this.createdAt,
  });

  final String id;
  final String entityType;
  final String entityId;
  final String operation;
  final String status;
  final int attemptCount;
  final DateTime createdAt;
}

class SyncDiagnosticsRepository {
  SyncDiagnosticsRepository(
    this._db,
    this._mediaStorage, {
    Future<Directory> Function()? backupRootDirProvider,
  }) : _backupRootDirProvider =
            backupRootDirProvider ?? getApplicationDocumentsDirectory;

  final AppDatabase _db;
  final MediaStorageService _mediaStorage;
  final Future<Directory> Function() _backupRootDirProvider;

  Stream<int> watchPendingOutboxCount() {
    final q = _db.customSelect(
      "SELECT COUNT(*) AS cnt FROM sync_outbox WHERE status IN ('pending', 'failed')",
      readsFrom: {_db.syncOutbox},
    );
    return q.watchSingle().map((r) => r.read<int>('cnt'));
  }

  Stream<List<OutboxEntrySummary>> watchRecentOutbox({int limit = 20}) {
    final q = _db.select(_db.syncOutbox)
      ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
      ..limit(limit);
    return q.watch().map(
          (rows) => rows
              .map(
                (r) => OutboxEntrySummary(
                  id: r.id,
                  entityType: r.entityType,
                  entityId: r.entityId,
                  operation: r.operation,
                  status: r.status,
                  attemptCount: r.attemptCount,
                  createdAt: DateTime.fromMillisecondsSinceEpoch(
                    r.createdAt,
                    isUtc: true,
                  ),
                ),
              )
              .toList(),
        );
  }

  /// Clears all local tables, attached media files, imported documents, and local backup archives.
  Future<void> clearAllLocalData() async {
    await _db.transaction(() async {
      // Child tables first to respect PRAGMA foreign_keys = ON cleanly.
      await _db.delete(_db.quizAttemptAnswers).go();
      await _db.delete(_db.quizQuestionExposures).go();
      await _db.delete(_db.quizAttempts).go();
      await _db.delete(_db.quizQuestions).go();
      await _db.delete(_db.interactiveQuizzes).go();
      await _db.delete(_db.chatMessages).go();
      await _db.delete(_db.chatConversations).go();
      await _db.delete(_db.chunkEmbeddings).go();
      await _db.delete(_db.embeddingSpaces).go();
      await _db.delete(_db.aiJobItems).go();
      await _db.delete(_db.aiJobs).go();
      await _db.delete(_db.lexicalPostings).go();
      await _db.delete(_db.lexicalDocLengths).go();
      await _db.delete(_db.lexicalTerms).go();
      // Clear optional FTS5 table if initialized.
      final ftsExists = await _db.customSelect(
        "SELECT name FROM sqlite_master WHERE type='table' AND name='document_chunks_fts'",
      ).get();
      if (ftsExists.isNotEmpty) {
        await _db.customStatement('DELETE FROM document_chunks_fts');
      }
      await _db.delete(_db.cardSourceLinks).go();
      await _db.delete(_db.flashcardMetadataItems).go();
      await _db.delete(_db.documentUnitReports).go();
      await _db.delete(_db.documentChunks).go();
      await _db.delete(_db.documentSections).go();
      await _db.delete(_db.documents).go();
      await _db.delete(_db.privacyConsents).go();
      await _db.delete(_db.reviewLogs).go();
      await _db.delete(_db.fsrsStates).go();
      await _db.delete(_db.cardMediaItems).go();
      await _db.delete(_db.studySessions).go();
      await _db.delete(_db.flashcards).go();
      await _db.delete(_db.decks).go();
      await _db.delete(_db.syncOutbox).go();
      await _db.delete(_db.syncCursors).go();
      await _db.delete(_db.backupRecords).go();
      await _db.delete(_db.userPreferences).go();
    });
    await _mediaStorage.clearAllMedia();
    final rootDir = await _backupRootDirProvider();
    final backupsDir = Directory(p.join(rootDir.path, 'backups'));
    if (await backupsDir.exists()) {
      await backupsDir.delete(recursive: true);
    }
    final documentsDir = Directory(p.join(rootDir.path, 'documents'));
    if (await documentsDir.exists()) {
      await documentsDir.delete(recursive: true);
    }
  }
}
