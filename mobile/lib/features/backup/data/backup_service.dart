import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/outbox_helper.dart';
import '../../../core/errors/app_exceptions.dart';
import '../../flashcards/domain/flashcard_item.dart';
import '../../media/data/media_storage_service.dart';

enum DuplicateImportStrategy {
  skip,
  overwrite,
  importAsCopy,
}

class BackupImportResult {
  const BackupImportResult({
    required this.decksImported,
    required this.cardsImported,
    required this.mediaImported,
  });

  final int decksImported;
  final int cardsImported;
  final int mediaImported;
}

/// Handles versioned JSON and ZIP backup export, validation, and atomic
/// transactional import/restore (FR-BACKUP-01..05, NFR-13).
class BackupService {
  BackupService(
    this._db,
    this._mediaStorage, {
    Future<Directory> Function()? exportDirProvider,
    Uuid? uuid,
  })  : _exportDirProvider = exportDirProvider ?? getApplicationDocumentsDirectory,
        _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final MediaStorageService _mediaStorage;
  final Future<Directory> Function() _exportDirProvider;
  final Uuid _uuid;

  static const String currentSchemaVersion = '1.0.0';

  Future<File> exportJsonFile() async {
    final payload = await _buildExportPayload(includeArchivePaths: false);
    final jsonString = const JsonEncoder.withIndent('  ').convert(payload);
    final dir = await _exportDirProvider();
    final backupsDir = Directory(p.join(dir.path, 'backups'));
    if (!await backupsDir.exists()) {
      await backupsDir.create(recursive: true);
    }
    final ts = DateTime.now().toUtc().millisecondsSinceEpoch;
    final file = File(p.join(backupsDir.path, 'flashcards_backup_$ts.json'));
    await file.writeAsString(jsonString, flush: true);

    await _recordBackupHistory(
      type: 'export_json',
      fileName: p.basename(file.path),
      cardCount: (payload['flashcards'] as List).length,
      deckCount: (payload['decks'] as List).length,
      mediaCount: (payload['card_media'] as List).length,
    );
    return file;
  }

  Future<File> exportZipFile() async {
    final payload = await _buildExportPayload(includeArchivePaths: true);
    final archive = Archive();

    final mediaList = payload['card_media'] as List<Map<String, Object?>>;
    for (final m in mediaList) {
      final localPath = m['_local_path'] as String?;
      final archivePath = m['archive_path'] as String?;
      m.remove('_local_path');
      if (localPath != null && archivePath != null) {
        final f = File(localPath);
        if (await f.exists()) {
          final bytes = await f.readAsBytes();
          archive.addFile(ArchiveFile(archivePath, bytes.length, bytes));
        }
      }
    }

    final cleanJsonBytes = utf8.encode(
      const JsonEncoder.withIndent('  ').convert(payload),
    );
    archive.addFile(
      ArchiveFile('data.json', cleanJsonBytes.length, cleanJsonBytes),
    );

    final manifestBytes = utf8.encode(
      const JsonEncoder.withIndent('  ').convert({
        'schema_version': currentSchemaVersion,
        'exported_at': payload['exported_at'],
        'algorithm_version': payload['algorithm_version'],
        'counts': {
          'decks': (payload['decks'] as List).length,
          'flashcards': (payload['flashcards'] as List).length,
          'fsrs_states': (payload['fsrs_states'] as List).length,
          'review_logs': (payload['review_logs'] as List).length,
          'card_media': mediaList.length,
        },
      }),
    );
    archive.addFile(
      ArchiveFile('manifest.json', manifestBytes.length, manifestBytes),
    );

    final encoded = ZipEncoder().encode(archive);
    final dir = await _exportDirProvider();
    final backupsDir = Directory(p.join(dir.path, 'backups'));
    if (!await backupsDir.exists()) {
      await backupsDir.create(recursive: true);
    }
    final ts = DateTime.now().toUtc().millisecondsSinceEpoch;
    final file = File(p.join(backupsDir.path, 'flashcards_backup_$ts.zip'));
    await file.writeAsBytes(encoded, flush: true);

    await _recordBackupHistory(
      type: 'export_zip',
      fileName: p.basename(file.path),
      cardCount: (payload['flashcards'] as List).length,
      deckCount: (payload['decks'] as List).length,
      mediaCount: mediaList.length,
    );
    return file;
  }

  Future<BackupImportResult> importFromFile({
    required String filePath,
    required DuplicateImportStrategy strategy,
  }) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw const BackupFormatException('Backup file not found.');
    }

    final ext = p.extension(filePath).toLowerCase();
    Map<String, dynamic> data;
    final archiveFiles = <String, List<int>>{};

    if (ext == '.zip') {
      final bytes = await file.readAsBytes();
      final archive = _decodeZipSafely(bytes);
      ArchiveFile? dataEntry;
      for (final entry in archive) {
        if (!entry.isFile) continue;
        _validateArchiveEntryPath(entry.name);
        if (entry.name == 'data.json') {
          dataEntry = entry;
        } else if (entry.name == 'manifest.json') {
          continue;
        } else {
          archiveFiles[entry.name] = entry.content as List<int>;
        }
      }
      if (dataEntry == null) {
        throw const BackupFormatException('Missing data.json inside ZIP.');
      }
      data = _decodeAndValidateJson(
        utf8.decode(dataEntry.content as List<int>),
      );
    } else if (ext == '.json') {
      final raw = await file.readAsString();
      data = _decodeAndValidateJson(raw);
    } else {
      throw BackupFormatException('Unsupported backup extension: $ext');
    }

    return _applyValidatedImport(
      data: data,
      archiveFiles: archiveFiles,
      strategy: strategy,
      fileName: p.basename(filePath),
    );
  }

  Future<Map<String, Object?>> _buildExportPayload({
    required bool includeArchivePaths,
  }) async {
    final decks = await (_db.select(_db.decks)
          ..where((d) => d.deletedAt.isNull()))
        .get();
    final cards = await (_db.select(_db.flashcards)
          ..where((c) => c.deletedAt.isNull()))
        .get();
    final fsrsRows = await _db.select(_db.fsrsStates).get();
    final reviewLogs = await _db.select(_db.reviewLogs).get();
    final mediaRows = await (_db.select(_db.cardMediaItems)
          ..where((m) => m.deletedAt.isNull()))
        .get();

    final activeCardIds = {for (final c in cards) c.id};

    return {
      'schema_version': currentSchemaVersion,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'algorithm_version': 'fsrs-5',
      'decks': decks
          .map(
            (d) => {
              'id': d.id,
              'name': d.name,
              'description': d.description,
              'color_value': d.colorValue,
              'created_at': d.createdAt,
              'updated_at': d.updatedAt,
              'revision': d.revision,
            },
          )
          .toList(),
      'flashcards': cards
          .map(
            (c) => {
              'id': c.id,
              'deck_id': c.deckId,
              'question': c.question,
              'answer': c.answer,
              'created_at': c.createdAt,
              'updated_at': c.updatedAt,
              'revision': c.revision,
            },
          )
          .toList(),
      'fsrs_states': fsrsRows
          .where((s) => activeCardIds.contains(s.cardId))
          .map(
            (s) => {
              'card_id': s.cardId,
              'state': s.state,
              'difficulty': s.difficulty,
              'stability': s.stability,
              'reps': s.reps,
              'lapses': s.lapses,
              'step': s.step,
              'due_at': s.dueAt,
              'last_review_at': s.lastReviewAt,
              'algorithm_version': s.algorithmVersion,
              'parameters_version': s.parametersVersion,
              'updated_at': s.updatedAt,
              'revision': s.revision,
            },
          )
          .toList(),
      'review_logs': reviewLogs
          .where((r) => activeCardIds.contains(r.cardId))
          .map(
            (r) => {
              'id': r.id,
              'card_id': r.cardId,
              'rating': r.rating,
              'state_before': r.stateBefore,
              'state_after': r.stateAfter,
              'reviewed_at': r.reviewedAt,
              'elapsed_days': r.elapsedDays,
              'scheduled_days': r.scheduledDays,
              'stability_after': r.stabilityAfter,
              'difficulty_after': r.difficultyAfter,
              'algorithm_version': r.algorithmVersion,
              'parameters_version': r.parametersVersion,
              'created_at': r.createdAt,
            },
          )
          .toList(),
      'card_media': mediaRows
          .where((m) => activeCardIds.contains(m.cardId))
          .map((m) {
            final subDir = m.mediaType == 'audio' ? 'audio' : 'images';
            final ext = p.extension(m.originalName);
            final archivePath = 'media/$subDir/${m.id}$ext';
            return <String, Object?>{
              'id': m.id,
              'card_id': m.cardId,
              'media_type': m.mediaType,
              'original_name': m.originalName,
              'mime_type': m.mimeType,
              'size_bytes': m.sizeBytes,
              'checksum_sha256': m.checksumSha256,
              'created_at': m.createdAt,
              if (includeArchivePaths) 'archive_path': archivePath,
              if (includeArchivePaths) '_local_path': m.localPath,
            };
          }).toList(),
    };
  }

  Archive _decodeZipSafely(List<int> bytes) {
    try {
      return ZipDecoder().decodeBytes(bytes);
    } catch (e) {
      throw BackupFormatException('Corrupted ZIP archive.', e);
    }
  }

  void _validateArchiveEntryPath(String entryName) {
    if (entryName.startsWith('/') ||
        entryName.startsWith('\\') ||
        entryName.contains('..') ||
        entryName.contains(':')) {
      throw BackupFormatException('Unsafe archive path rejected: $entryName');
    }
  }

  Map<String, dynamic> _decodeAndValidateJson(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (e) {
      throw BackupFormatException('Invalid JSON backup file.', e);
    }

    if (decoded is! Map<String, dynamic>) {
      throw const BackupFormatException('Backup root must be a JSON object.');
    }
    if (decoded['schema_version'] != currentSchemaVersion) {
      throw BackupFormatException(
        'Unsupported schema_version: ${decoded['schema_version']}',
      );
    }
    if (decoded['decks'] is! List || decoded['flashcards'] is! List) {
      throw const BackupFormatException(
        'Backup missing required decks or flashcards lists.',
      );
    }

    for (final d in decoded['decks'] as List) {
      if (d is! Map<String, dynamic> ||
          (d['id'] as String? ?? '').trim().isEmpty ||
          (d['name'] as String? ?? '').trim().isEmpty) {
        throw const BackupFormatException('Invalid deck record in backup.');
      }
    }

    for (final c in decoded['flashcards'] as List) {
      if (c is! Map<String, dynamic> ||
          (c['id'] as String? ?? '').trim().isEmpty ||
          (c['question'] as String? ?? '').trim().isEmpty ||
          (c['answer'] as String? ?? '').trim().isEmpty) {
        throw const BackupFormatException(
          'Invalid flashcard record (empty question/answer or id).',
        );
      }
    }

    return decoded;
  }

  Future<BackupImportResult> _applyValidatedImport({
    required Map<String, dynamic> data,
    required Map<String, List<int>> archiveFiles,
    required DuplicateImportStrategy strategy,
    required String fileName,
  }) async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final decksList = (data['decks'] as List).cast<Map<String, dynamic>>();
    final cardsList = (data['flashcards'] as List).cast<Map<String, dynamic>>();
    final fsrsList =
        ((data['fsrs_states'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final logsList =
        ((data['review_logs'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final mediaList =
        ((data['card_media'] as List?) ?? const []).cast<Map<String, dynamic>>();

    // Pre-validate media entries (path safety, presence, extension/size, and
    // SHA-256 checksum) in memory before opening a transaction or writing files
    // to disk (FR-BACKUP-02, FR-BACKUP-05, DEF-004).
    final validatedMediaByCardId =
        <String, List<({List<int> bytes, String originalName, MediaType type})>>{};
    for (final m in mediaList) {
      final archivePath = m['archive_path'] as String?;
      if (archivePath == null) continue;
      _validateArchiveEntryPath(archivePath);
      final bytes = archiveFiles[archivePath];
      if (bytes == null) {
        throw BackupFormatException(
          'Missing referenced media file in archive: $archivePath',
        );
      }
      final origName =
          (m['original_name'] as String?) ?? p.basename(archivePath);
      final mediaType =
          MediaType.fromValue(m['media_type'] as String? ?? 'image');
      MediaStorageService.validateBytes(
        bytes: bytes,
        originalName: origName,
        mediaType: mediaType,
      );

      final expectedSha = (m['checksum_sha256'] as String?)?.trim();
      if (expectedSha != null && expectedSha.isNotEmpty) {
        final actualSha = sha256.convert(bytes).toString();
        if (actualSha != expectedSha) {
          throw BackupFormatException(
            'Media checksum mismatch for $archivePath',
          );
        }
      }

      validatedMediaByCardId
          .putIfAbsent(m['card_id'] as String, () => [])
          .add((bytes: bytes, originalName: origName, type: mediaType));
    }

    var decksImported = 0;
    var cardsImported = 0;
    var mediaImported = 0;

    final fsrsByCard = {for (final s in fsrsList) s['card_id'] as String: s};
    final newlyCreatedLocalPaths = <String>[];
    final replacedMediaPathsToDelete = <String>[];

    try {
      await _db.transaction(() async {
        final deckIdRemap = <String, String?>{};
        for (final d in decksList) {
          final origId = d['id'] as String;
          final existing = await (_db.select(_db.decks)
                ..where((row) => row.id.equals(origId)))
              .getSingleOrNull();

          String targetId = origId;
          if (existing != null) {
            if (strategy == DuplicateImportStrategy.skip) {
              // Do not attach imported active cards to a soft-deleted deck.
              deckIdRemap[origId] = existing.deletedAt == null ? origId : null;
              continue;
            }
            if (strategy == DuplicateImportStrategy.importAsCopy) {
              targetId = _uuid.v4();
            }
          }
          deckIdRemap[origId] = targetId;

          await _db.into(_db.decks).insertOnConflictUpdate(
                DecksCompanion.insert(
                  id: targetId,
                  name: (d['name'] as String).trim(),
                  description: Value((d['description'] as String?) ?? ''),
                  colorValue: Value((d['color_value'] as int?) ?? 0xFF1E5AA8),
                  createdAt: (d['created_at'] as int?) ?? nowMs,
                  updatedAt: nowMs,
                  revision: Value(((existing?.revision ?? 0) + 1)),
                  deletedAt: const Value(null),
                  syncStatus: const Value('pending'),
                ),
              );
          decksImported++;
        }

        final cardIdRemap = <String, String>{};
        for (final c in cardsList) {
          final origCardId = c['id'] as String;
          final existing = await (_db.select(_db.flashcards)
                ..where((row) => row.id.equals(origCardId)))
              .getSingleOrNull();

          String targetCardId = origCardId;
          if (existing != null) {
            if (strategy == DuplicateImportStrategy.skip) {
              continue;
            }
            if (strategy == DuplicateImportStrategy.importAsCopy) {
              targetCardId = _uuid.v4();
            }
          }
          cardIdRemap[origCardId] = targetCardId;

          final origDeckId = c['deck_id'] as String?;
          final mappedDeckId =
              origDeckId == null ? null : deckIdRemap[origDeckId];

          await _db.into(_db.flashcards).insertOnConflictUpdate(
                FlashcardsCompanion.insert(
                  id: targetCardId,
                  deckId: Value(mappedDeckId),
                  question: (c['question'] as String).trim(),
                  answer: (c['answer'] as String).trim(),
                  createdAt: (c['created_at'] as int?) ?? nowMs,
                  updatedAt: nowMs,
                  revision: Value((existing?.revision ?? 0) + 1),
                  deletedAt: const Value(null),
                  syncStatus: const Value('pending'),
                ),
              );

          final fsrsData = fsrsByCard[origCardId];
          await _db.into(_db.fsrsStates).insertOnConflictUpdate(
                FsrsStatesCompanion.insert(
                  cardId: targetCardId,
                  state: Value((fsrsData?['state'] as int?) ?? 0),
                  difficulty: Value(
                    ((fsrsData?['difficulty'] as num?) ?? 0.0).toDouble(),
                  ),
                  stability: Value(
                    ((fsrsData?['stability'] as num?) ?? 0.0).toDouble(),
                  ),
                  reps: Value((fsrsData?['reps'] as int?) ?? 0),
                  lapses: Value((fsrsData?['lapses'] as int?) ?? 0),
                  step: Value((fsrsData?['step'] as int?) ?? 0),
                  dueAt: (fsrsData?['due_at'] as int?) ?? nowMs,
                  lastReviewAt: Value(fsrsData?['last_review_at'] as int?),
                  algorithmVersion: Value(
                    (fsrsData?['algorithm_version'] as String?) ?? 'fsrs-5',
                  ),
                  parametersVersion: Value(
                    (fsrsData?['parameters_version'] as String?) ??
                        'default-w19-v5',
                  ),
                  updatedAt: nowMs,
                ),
              );

          if (existing != null && strategy == DuplicateImportStrategy.overwrite) {
            final oldMedia = await (_db.select(_db.cardMediaItems)
                  ..where(
                    (m) => m.cardId.equals(targetCardId) & m.deletedAt.isNull(),
                  ))
                .get();
            for (final om in oldMedia) {
              replacedMediaPathsToDelete.add(om.localPath);
            }
            await (_db.update(_db.cardMediaItems)
                  ..where(
                    (m) => m.cardId.equals(targetCardId) & m.deletedAt.isNull(),
                  ))
                .write(CardMediaItemsCompanion(deletedAt: Value(nowMs)));
          }

          for (final item in validatedMediaByCardId[origCardId] ?? const []) {
            final staged = await _mediaStorage.importFromBytes(
              bytes: item.bytes,
              originalName: item.originalName,
              mediaType: item.type,
            );
            newlyCreatedLocalPaths.add(staged.localPath);
            await _db.into(_db.cardMediaItems).insert(
                  CardMediaItemsCompanion.insert(
                    id: _uuid.v4(),
                    cardId: targetCardId,
                    mediaType: staged.mediaType.value,
                    localPath: staged.localPath,
                    originalName: staged.originalName,
                    mimeType: staged.mimeType,
                    sizeBytes: staged.sizeBytes,
                    checksumSha256: Value(staged.checksumSha256),
                    createdAt: nowMs,
                  ),
                );
            mediaImported++;
          }

          await enqueueOutboxEvent(
            _db,
            uuid: _uuid,
            entityType: 'flashcard',
            entityId: targetCardId,
            operation: 'upsert',
            nowMs: nowMs,
            payload: {
              'id': targetCardId,
              'deck_id': mappedDeckId,
              'question': (c['question'] as String).trim(),
              'answer': (c['answer'] as String).trim(),
              'updated_at': nowMs,
            },
          );
          cardsImported++;
        }

        for (final log in logsList) {
          final origCardId = log['card_id'] as String?;
          final mappedCardId =
              origCardId == null ? null : cardIdRemap[origCardId];
          if (mappedCardId == null) continue;
          final logId = strategy == DuplicateImportStrategy.importAsCopy
              ? _uuid.v4()
              : (log['id'] as String? ?? _uuid.v4());
          await _db.into(_db.reviewLogs).insert(
                ReviewLogsCompanion.insert(
                  id: logId,
                  cardId: mappedCardId,
                  rating: (log['rating'] as int?) ?? 3,
                  stateBefore: (log['state_before'] as int?) ?? 0,
                  stateAfter: (log['state_after'] as int?) ?? 1,
                  reviewedAt: (log['reviewed_at'] as int?) ?? nowMs,
                  elapsedDays:
                      ((log['elapsed_days'] as num?) ?? 0.0).toDouble(),
                  scheduledDays:
                      ((log['scheduled_days'] as num?) ?? 0.0).toDouble(),
                  stabilityAfter:
                      ((log['stability_after'] as num?) ?? 1.0).toDouble(),
                  difficultyAfter:
                      ((log['difficulty_after'] as num?) ?? 5.0).toDouble(),
                  algorithmVersion:
                      (log['algorithm_version'] as String?) ?? 'fsrs-5',
                  parametersVersion:
                      (log['parameters_version'] as String?) ??
                          'default-w19-v5',
                  createdAt: (log['created_at'] as int?) ?? nowMs,
                ),
                mode: InsertMode.insertOrIgnore,
              );
        }
      });
    } catch (e) {
      for (final path in newlyCreatedLocalPaths) {
        await _mediaStorage.deleteLocalFileIfExists(path);
      }
      rethrow;
    }

    for (final oldPath in replacedMediaPathsToDelete) {
      await _mediaStorage.deleteLocalFileIfExists(oldPath);
    }

    await _recordBackupHistory(
      type: 'import',
      fileName: fileName,
      cardCount: cardsImported,
      deckCount: decksImported,
      mediaCount: mediaImported,
    );

    return BackupImportResult(
      decksImported: decksImported,
      cardsImported: cardsImported,
      mediaImported: mediaImported,
    );
  }

  Future<void> _recordBackupHistory({
    required String type,
    required String fileName,
    required int cardCount,
    required int deckCount,
    required int mediaCount,
  }) async {
    await _db.into(_db.backupRecords).insert(
          BackupRecordsCompanion.insert(
            id: _uuid.v4(),
            backupType: type,
            fileName: fileName,
            schemaVersion: currentSchemaVersion,
            cardCount: cardCount,
            deckCount: deckCount,
            mediaCount: mediaCount,
            createdAt: DateTime.now().toUtc().millisecondsSinceEpoch,
          ),
        );
  }
}
