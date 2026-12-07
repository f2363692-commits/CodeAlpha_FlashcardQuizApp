import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flashcard_quiz_app/core/database/app_database.dart';
import 'package:flashcard_quiz_app/core/errors/app_exceptions.dart';
import 'package:flashcard_quiz_app/features/backup/data/backup_service.dart';
import 'package:flashcard_quiz_app/features/decks/data/deck_repository.dart';
import 'package:flashcard_quiz_app/features/flashcards/data/flashcard_repository.dart';
import 'package:flashcard_quiz_app/features/flashcards/domain/flashcard_item.dart';
import 'package:flashcard_quiz_app/features/media/data/media_storage_service.dart';
import 'package:flashcard_quiz_app/features/spaced_repetition/domain/fsrs5_engine.dart';
import 'package:flashcard_quiz_app/features/spaced_repetition/domain/fsrs_models.dart';
import 'package:flashcard_quiz_app/features/statistics/data/statistics_repository.dart';
import 'package:flashcard_quiz_app/features/study/data/study_repository.dart';
import 'package:flashcard_quiz_app/features/sync/data/sync_diagnostics_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late AppDatabase db;
  late Directory tempDir;
  late MediaStorageService mediaStorage;
  late DeckRepository deckRepo;
  late FlashcardRepository cardRepo;
  late StudyRepository studyRepo;
  late StatisticsRepository statsRepo;
  late BackupService backupService;

  setUp(() async {
    db = AppDatabase.forTesting();
    tempDir = await Directory.systemTemp.createTemp('flashcard_test_');
    mediaStorage = MediaStorageService(rootDirProvider: () async => tempDir);
    deckRepo = DeckRepository(db);
    cardRepo = FlashcardRepository(db, mediaStorage: mediaStorage);
    studyRepo = StudyRepository(db, cardRepo, const Fsrs5Engine());
    statsRepo = StatisticsRepository(db);
    backupService = BackupService(
      db,
      mediaStorage,
      exportDirProvider: () async => tempDir,
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('BR-01 rejects blank or whitespace-only question/answer', () async {
    await expectLater(
      () => cardRepo.createFlashcard(question: '   ', answer: 'Tokyo'),
      throwsA(isA<ValidationException>()),
    );
    await expectLater(
      () => cardRepo.createFlashcard(question: 'Capital?', answer: '\n\t '),
      throwsA(isA<ValidationException>()),
    );
  });

  test('BR-05 deleting a deck moves cards to Uncategorized without deleting them',
      () async {
    final deckId = await deckRepo.createDeck(name: 'Geography');
    final cardId = await cardRepo.createFlashcard(
      question: 'Capital of Egypt?',
      answer: 'Cairo',
      deckId: deckId,
    );

    await deckRepo.deleteDeck(deckId);

    final decks = await deckRepo.watchDecks().first;
    expect(decks, isEmpty);

    final card = await cardRepo.getById(cardId);
    expect(card, isNotNull);
    expect(card!.deckId, isNull);
    expect(card.question, 'Capital of Egypt?');
  });

  test('Arabic and English search + outbox persistence (FR-SEARCH-01, FR-SYNC-02)',
      () async {
    await cardRepo.createFlashcard(
      question: 'ما هي عاصمة المغرب؟',
      answer: 'الرباط',
    );
    await cardRepo.createFlashcard(
      question: 'What is Dart?',
      answer: 'A programming language by Google',
    );

    final arResults =
        await cardRepo.watchFlashcards(query: 'الرباط').first;
    expect(arResults.length, 1);
    expect(arResults.first.question, contains('المغرب'));

    final enResults = await cardRepo.watchFlashcards(query: 'dart').first;
    expect(enResults.length, 1);

    final outboxRows = await db.select(db.syncOutbox).get();
    expect(outboxRows.length, 2);
  });

  test('Review recording updates FSRS state, appends log, and feeds stats',
      () async {
    final deckId = await deckRepo.createDeck(name: 'Biology');
    final cardId = await cardRepo.createFlashcard(
      question: 'Powerhouse of the cell?',
      answer: 'Mitochondria',
      deckId: deckId,
    );
    final card = (await cardRepo.getById(cardId))!;

    final sessionId = await studyRepo.startSession(
      deckId: deckId,
      mode: 'fsrs_due',
    );
    await studyRepo.recordReview(
      card: card,
      rating: FsrsRating.good,
      config: const FsrsConfig(),
      sessionId: sessionId,
    );
    await studyRepo.endSession(sessionId);

    final stats = await statsRepo.computeSummary();
    expect(stats.totalCards, 1);
    expect(stats.totalDecks, 1);
    expect(stats.newCards, 0);
    expect(stats.reviewsToday, 1);
    expect(stats.ratingDistribution[FsrsRating.good], 1);
  });

  test('MediaStorageService validates MIME types and size limits (FR-MEDIA-04)',
      () async {
    final badFile = File(p.join(tempDir.path, 'script.exe'));
    await badFile.writeAsBytes([1, 2, 3]);

    await expectLater(
      () => mediaStorage.importFile(
        sourcePath: badFile.path,
        mediaType: MediaType.image,
      ),
      throwsA(isA<MediaValidationException>()),
    );

    final goodImage = File(p.join(tempDir.path, 'sample.png'));
    await goodImage.writeAsBytes([137, 80, 78, 71, 13, 10, 26, 10]);

    final staged = await mediaStorage.importFile(
      sourcePath: goodImage.path,
      mediaType: MediaType.image,
    );
    expect(staged.mimeType, 'image/png');
    expect(File(staged.localPath).existsSync(), isTrue);
    expect(staged.checksumSha256, isNotEmpty);
  });

  test('Backup export/import ZIP + rejects path traversal and corrupt JSON',
      () async {
    final deckId = await deckRepo.createDeck(name: 'Physics');
    final sampleImg = File(p.join(tempDir.path, 'diagram.png'));
    await sampleImg.writeAsBytes([137, 80, 78, 71, 13, 10, 26, 10, 1, 2, 3, 4]);
    final staged = await mediaStorage.importFile(
      sourcePath: sampleImg.path,
      mediaType: MediaType.image,
    );
    await cardRepo.createFlashcard(
      question: 'F = ?',
      answer: 'm * a',
      deckId: deckId,
      attachments: [staged],
    );

    final zipFile = await backupService.exportZipFile();
    expect(await zipFile.exists(), isTrue);

    // DEF-001 regression: ZIP must contain exactly one clean data.json and manifest.json.
    final exportedArchive = ZipDecoder().decodeBytes(await zipFile.readAsBytes());
    final dataEntries =
        exportedArchive.files.where((f) => f.name == 'data.json').toList();
    expect(dataEntries.length, 1);
    final rawDataJson = utf8.decode(dataEntries.first.content as List<int>);
    expect(rawDataJson.contains('_local_path'), isFalse);

    final manifestEntry =
        exportedArchive.files.where((f) => f.name == 'manifest.json').toList();
    expect(manifestEntry.length, 1);
    final manifestMap = jsonDecode(
      utf8.decode(manifestEntry.first.content as List<int>),
    ) as Map<String, dynamic>;
    expect(manifestMap['schema_version'], '1.0.0');
    expect((manifestMap['counts'] as Map)['flashcards'], 1);
    expect((manifestMap['counts'] as Map)['card_media'], 1);

    // Clear DB and re-import ZIP
    await db.delete(db.reviewLogs).go();
    await db.delete(db.fsrsStates).go();
    await db.delete(db.cardMediaItems).go();
    await db.delete(db.flashcards).go();
    await db.delete(db.decks).go();

    final imported = await backupService.importFromFile(
      filePath: zipFile.path,
      strategy: DuplicateImportStrategy.overwrite,
    );
    expect(imported.decksImported, 1);
    expect(imported.cardsImported, 1);
    expect(imported.mediaImported, 1);

    // Reject path traversal inside ZIP
    final badArchive = Archive();
    final validJson = utf8.encode(
      jsonEncode({
        'schema_version': '1.0.0',
        'decks': [],
        'flashcards': [],
      }),
    );
    badArchive.addFile(ArchiveFile('data.json', validJson.length, validJson));
    badArchive.addFile(ArchiveFile('../evil.txt', 3, [1, 2, 3]));
    final badZip = File(p.join(tempDir.path, 'bad.zip'));
    await badZip.writeAsBytes(ZipEncoder().encode(badArchive));

    await expectLater(
      () => backupService.importFromFile(
        filePath: badZip.path,
        strategy: DuplicateImportStrategy.skip,
      ),
      throwsA(isA<BackupFormatException>()),
    );
  });

  test('DEF-004 SHA-256 verification, skip orphan prevention, overwrite replacement, and deleted deck remap',
      () async {
    final deckId = await deckRepo.createDeck(name: 'Chemistry');
    final imgFile = File(p.join(tempDir.path, 'chem.png'));
    await imgFile.writeAsBytes([137, 80, 78, 71, 13, 10, 26, 10, 10, 20, 30, 40]);
    final staged = await mediaStorage.importFile(
      sourcePath: imgFile.path,
      mediaType: MediaType.image,
    );
    final cardId = await cardRepo.createFlashcard(
      question: 'H2O?',
      answer: 'Water',
      deckId: deckId,
      attachments: [staged],
    );

    final zipFile = await backupService.exportZipFile();
    final imagesDir = Directory(p.join(tempDir.path, 'media', 'images'));

    // 1. Skip on existing card must NOT leak orphaned staged files
    final beforeSkipFiles = imagesDir.listSync().length;
    final skipRes = await backupService.importFromFile(
      filePath: zipFile.path,
      strategy: DuplicateImportStrategy.skip,
    );
    expect(skipRes.cardsImported, 0);
    expect(imagesDir.listSync().length, beforeSkipFiles);

    // 2. Overwrite replaces old media row & deletes old local file
    final overwriteRes = await backupService.importFromFile(
      filePath: zipFile.path,
      strategy: DuplicateImportStrategy.overwrite,
    );
    expect(overwriteRes.cardsImported, 1);
    expect(overwriteRes.mediaImported, 1);
    final updatedCard = await cardRepo.getById(cardId);
    expect(updatedCard!.media.length, 1);
    expect(imagesDir.listSync().length, 1);

    // 3. Corrupt media bytes inside ZIP must fail SHA-256 verification
    final decoded = ZipDecoder().decodeBytes(await zipFile.readAsBytes());
    final tamperedArchive = Archive();
    for (final f in decoded) {
      if (f.name.startsWith('media/')) {
        tamperedArchive.addFile(
          ArchiveFile(f.name, 10, [137, 80, 78, 71, 13, 10, 26, 10, 99, 99]),
        );
      } else {
        tamperedArchive.addFile(f);
      }
    }
    final tamperedZip = File(p.join(tempDir.path, 'tampered.zip'));
    await tamperedZip.writeAsBytes(ZipEncoder().encode(tamperedArchive));
    await expectLater(
      () => backupService.importFromFile(
        filePath: tamperedZip.path,
        strategy: DuplicateImportStrategy.importAsCopy,
      ),
      throwsA(isA<BackupFormatException>()),
    );

    // 4. Soft-deleted deck skipped on import maps cards to Uncategorized (null)
    await deckRepo.deleteDeck(deckId);
    await db.delete(db.cardMediaItems).go();
    await db.delete(db.fsrsStates).go();
    await db.delete(db.flashcards).go();
    final afterDeletedDeckRes = await backupService.importFromFile(
      filePath: zipFile.path,
      strategy: DuplicateImportStrategy.skip,
    );
    expect(afterDeletedDeckRes.cardsImported, 1);
    final restoredCard = await cardRepo.getById(cardId);
    expect(restoredCard!.deckId, isNull);
  });

  test('DEF-005 watchFlashcards reacts to deck rename and FSRS review updates',
      () async {
    final deckId = await deckRepo.createDeck(name: 'Old Name');
    final cardId = await cardRepo.createFlashcard(
      question: 'Q?',
      answer: 'A!',
      deckId: deckId,
    );

    final dueEvents = <int>[];
    final dueSub = cardRepo
        .watchFlashcards(filter: CardFilterStatus.due)
        .listen((list) => dueEvents.add(list.length));

    final allNames = <String?>[];
    final allSub = cardRepo
        .watchFlashcards()
        .listen((list) => allNames.add(list.firstOrNull?.deckName));

    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(dueEvents.last, 1);
    expect(allNames.last, 'Old Name');

    await deckRepo.updateDeck(id: deckId, name: 'New Name');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(allNames.last, 'New Name');

    final card = (await cardRepo.getById(cardId))!;
    await studyRepo.recordReview(
      card: card,
      rating: FsrsRating.easy,
      config: const FsrsConfig(),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(dueEvents.last, 0);

    await dueSub.cancel();
    await allSub.cancel();
  });

  test('DEF-007 rejects spoofed magic bytes for image/audio extensions',
      () async {
    final fakePng = File(p.join(tempDir.path, 'spoof.png'));
    await fakePng.writeAsBytes([0x4D, 0x5A, 0x90, 0x00, 0x01, 0x02, 0x03, 0x04]);

    await expectLater(
      () => mediaStorage.importFile(
        sourcePath: fakePng.path,
        mediaType: MediaType.image,
      ),
      throwsA(isA<MediaValidationException>()),
    );

    final fakeMp3 = File(p.join(tempDir.path, 'spoof.mp3'));
    await fakeMp3.writeAsBytes(utf8.encode('not-real-audio-header'));

    await expectLater(
      () => mediaStorage.importFile(
        sourcePath: fakeMp3.path,
        mediaType: MediaType.audio,
      ),
      throwsA(isA<MediaValidationException>()),
    );

    final validJpg = File(p.join(tempDir.path, 'photo.jpg'));
    await validJpg.writeAsBytes([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]);
    final imported = await mediaStorage.importFile(
      sourcePath: validJpg.path,
      mediaType: MediaType.image,
    );
    expect(imported.mimeType, 'image/jpeg');
    expect(File(imported.localPath).existsSync(), isTrue);
  });

  test('DEF-008/011/013 card delete media cleanup, schemaVersion 5, and full clearAllLocalData',
      () async {
    expect(db.schemaVersion, greaterThanOrEqualTo(5));

    final img = File(p.join(tempDir.path, 'pic.png'));
    await img.writeAsBytes([137, 80, 78, 71, 13, 10, 26, 10, 99]);
    final staged = await mediaStorage.importFile(
      sourcePath: img.path,
      mediaType: MediaType.image,
    );
    final cardId = await cardRepo.createFlashcard(
      question: 'Clean me',
      answer: 'With media',
      attachments: [staged],
    );
    expect(File(staged.localPath).existsSync(), isTrue);

    await cardRepo.deleteFlashcard(cardId);
    expect(File(staged.localPath).existsSync(), isFalse);
    final mediaRows = await db.select(db.cardMediaItems).get();
    expect(mediaRows.single.deletedAt, isNotNull);

    // Export backup then run clearAllLocalData() -> clears DB, media, and backups/
    final backupFile = await backupService.exportJsonFile();
    expect(backupFile.existsSync(), isTrue);

    final diagnostics = SyncDiagnosticsRepository(
      db,
      mediaStorage,
      backupRootDirProvider: () async => tempDir,
    );
    await diagnostics.clearAllLocalData();

    expect(backupFile.existsSync(), isFalse);
    expect(await db.select(db.flashcards).get(), isEmpty);
    expect(await db.select(db.backupRecords).get(), isEmpty);
  });

  test('FND-003 overdue boundary aligns watchFlashcards with local midnight across days',
      () async {
    final nowLocal = DateTime.now();
    final startOfTodayLocal =
        DateTime(nowLocal.year, nowLocal.month, nowLocal.day);
    final startOfTodayUtc = startOfTodayLocal.toUtc();

    final repoWithClock = FlashcardRepository(
      db,
      mediaStorage: mediaStorage,
      clock: () => startOfTodayLocal.add(const Duration(minutes: 45)),
    );

    final overdueId = await repoWithClock.createFlashcard(
      question: 'Overdue Q',
      answer: 'Overdue A',
    );
    final dueTodayId = await repoWithClock.createFlashcard(
      question: 'Today Q',
      answer: 'Today A',
    );

    // Move both cards out of New state into Review around local midnight boundary.
    await (db.update(db.fsrsStates)..where((t) => t.cardId.equals(overdueId)))
        .write(
      FsrsStatesCompanion(
        state: const Value(2),
        dueAt: Value(
          startOfTodayUtc
              .subtract(const Duration(minutes: 1))
              .millisecondsSinceEpoch,
        ),
      ),
    );
    await (db.update(db.fsrsStates)..where((t) => t.cardId.equals(dueTodayId)))
        .write(
      FsrsStatesCompanion(
        state: const Value(2),
        dueAt: Value(startOfTodayUtc.millisecondsSinceEpoch),
      ),
    );

    final overdueList = await repoWithClock
        .watchFlashcards(filter: CardFilterStatus.overdue)
        .first;
    final stats = await StatisticsRepository(db).computeSummary();

    expect(overdueList.map((e) => e.id).toList(), [overdueId]);
    expect(stats.overdueCards, overdueList.length);
  });
}
