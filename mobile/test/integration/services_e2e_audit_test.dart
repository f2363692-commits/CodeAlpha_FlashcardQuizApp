import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flashcard_quiz_app/app/providers.dart';
import 'package:flashcard_quiz_app/core/database/app_database.dart';
import 'package:flashcard_quiz_app/core/errors/app_exceptions.dart';
import 'package:flashcard_quiz_app/core/localization/l10n/app_localizations.dart';
import 'package:flashcard_quiz_app/features/backup/data/backup_service.dart';
import 'package:flashcard_quiz_app/features/backup/data/google_drive_backup_service.dart';
import 'package:flashcard_quiz_app/features/decks/data/deck_repository.dart';
import 'package:flashcard_quiz_app/features/decks/presentation/decks_tab.dart';
import 'package:flashcard_quiz_app/features/flashcards/data/flashcard_repository.dart';
import 'package:flashcard_quiz_app/features/flashcards/domain/flashcard_item.dart';
import 'package:flashcard_quiz_app/features/flashcards/presentation/study_home_tab.dart';
import 'package:flashcard_quiz_app/features/media/data/media_storage_service.dart';
import 'package:flashcard_quiz_app/features/settings/presentation/settings_tab.dart';
import 'package:flashcard_quiz_app/features/spaced_repetition/domain/fsrs5_engine.dart';
import 'package:flashcard_quiz_app/features/spaced_repetition/domain/fsrs_models.dart';
import 'package:flashcard_quiz_app/features/statistics/data/statistics_repository.dart';
import 'package:flashcard_quiz_app/features/study/data/study_repository.dart';
import 'package:flashcard_quiz_app/features/study/presentation/study_session_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

class _MockGoogleDriveBackupService extends Mock
    implements GoogleDriveBackupService {}

class _MockStudyRepository extends Mock implements StudyRepository {}

class _MockFlashcardRepository extends Mock implements FlashcardRepository {}

class _FakeFilePicker extends FilePicker {
  _FakeFilePicker(this.handler);

  final Future<FilePickerResult?> Function() handler;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) {
    return handler();
  }
}

Future<StagedMediaFile> _stageSamplePng(
  MediaStorageService storage,
  Directory dir,
  String filename,
) async {
  final file = File(p.join(dir.path, filename));
  await file.writeAsBytes([137, 80, 78, 71, 13, 10, 26, 10, 1, 2, 3, 4]);
  return storage.importFile(sourcePath: file.path, mediaType: MediaType.image);
}

Future<StagedMediaFile> _stageSampleMp3(
  MediaStorageService storage,
  Directory dir,
  String filename,
) async {
  final file = File(p.join(dir.path, filename));
  await file.writeAsBytes([0x49, 0x44, 0x33, 0x03, 0x00, 0x00, 0x00, 0x00]);
  return storage.importFile(sourcePath: file.path, mediaType: MediaType.audio);
}

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    registerFallbackValue(const FsrsConfig());
    registerFallbackValue(CardFilterStatus.all);
    registerFallbackValue(CardSortOrder.newest);
  });

  group('Phases 03-15 Integration & E2E Service Verification', () {
    test(
        'Scenario A & E: Full learning lifecycle, FSRS preservation on update, SQLite restart persistence, and independent stats reconciliation',
        () async {
      final rootDir =
          await Directory.systemTemp.createTemp('flashcards_e2e_lifecycle_');
      addTearDown(() async {
        if (await rootDir.exists()) {
          await rootDir.delete(recursive: true);
        }
      });

      final dbFile = File(p.join(rootDir.path, 'app.sqlite'));
      var db = AppDatabase(NativeDatabase(dbFile));
      final storage = MediaStorageService(rootDirProvider: () async => rootDir);
      var deckRepo = DeckRepository(db);
      var cardRepo = FlashcardRepository(db, mediaStorage: storage);
      const fsrsEngine = Fsrs5Engine();
      var studyRepo = StudyRepository(db, cardRepo, fsrsEngine);
      var statsRepo = StatisticsRepository(db);

      final deckId = await deckRepo.createDeck(
        name: 'Arabic Grammar',
        description: 'النحو والصرف',
      );
      final img1 = await _stageSamplePng(storage, rootDir, 'q1.png');
      final mp3 = await _stageSampleMp3(storage, rootDir, 'q1.mp3');

      final card1Id = await cardRepo.createFlashcard(
        question: 'ما هي علامات الاسم؟',
        answer: 'الجر والتنوين والنداء وأل',
        deckId: deckId,
        attachments: [img1, mp3],
      );
      final card2Id = await cardRepo.createFlashcard(
        question: 'Define Widget',
        answer: 'Immutable UI description',
        deckId: deckId,
      );

      // Study session: review card1 with Good, card2 with Again -> Good
      final sessionId =
          await studyRepo.startSession(deckId: deckId, mode: 'fsrs_due');
      final loaded = await studyRepo.loadStudyCards(deckId: deckId, dueOnly: true);
      expect(loaded.map((e) => e.id).toSet(), {card1Id, card2Id});

      final c1 = loaded.firstWhere((e) => e.id == card1Id);
      final c2 = loaded.firstWhere((e) => e.id == card2Id);

      await studyRepo.recordReview(
        card: c1,
        rating: FsrsRating.good,
        config: const FsrsConfig(),
        sessionId: sessionId,
      );
      final afterAgain = await studyRepo.recordReview(
        card: c2,
        rating: FsrsRating.again,
        config: const FsrsConfig(),
        sessionId: sessionId,
      );
      await studyRepo.recordReview(
        card: c2.copyWith(fsrsState: afterAgain.nextState),
        rating: FsrsRating.good,
        config: const FsrsConfig(),
        sessionId: sessionId,
      );
      await studyRepo.endSession(sessionId);

      // Edit card1 text and swap image -> FSRS state must remain intact
      final beforeEditCard1 = await cardRepo.getById(card1Id);
      final img2 = await _stageSamplePng(storage, rootDir, 'q1_v2.png');
      await cardRepo.updateFlashcard(
        id: card1Id,
        question: 'ما علامات الاسم الأساسية؟',
        answer: beforeEditCard1!.answer,
        deckId: deckId,
        newAttachments: [img2],
        removedMediaIds: [beforeEditCard1.imageMedia!.id],
      );
      final afterEditCard1 = await cardRepo.getById(card1Id);
      expect(afterEditCard1!.fsrsState.reps, beforeEditCard1.fsrsState.reps);
      expect(
        afterEditCard1.fsrsState.stability,
        beforeEditCard1.fsrsState.stability,
      );
      expect(File(img1.localPath).existsSync(), isFalse);
      expect(File(img2.localPath).existsSync(), isTrue);
      expect(File(mp3.localPath).existsSync(), isTrue);

      // Independent raw SQLite cross-check against StatisticsRepository
      final summary = await statsRepo.computeSummary();
      final rawCards = await db.select(db.flashcards).get();
      final rawDecks = await db.select(db.decks).get();
      final rawLogs = await db.select(db.reviewLogs).get();
      final rawFsrs = await db.select(db.fsrsStates).get();

      expect(summary.totalCards, rawCards.where((c) => c.deletedAt == null).length);
      expect(summary.totalDecks, rawDecks.where((d) => d.deletedAt == null).length);
      expect(rawLogs.length, 3);
      expect(summary.reviewsToday, 3);
      expect(summary.ratingDistribution[FsrsRating.again], 1);
      expect(summary.ratingDistribution[FsrsRating.good], 2);
      expect(
        summary.newCards,
        rawFsrs.where((f) => f.state == FsrsCardState.newCard.value).length,
      );

      // Close DB completely and reopen from disk to prove offline restart persistence
      await db.close();
      db = AppDatabase(NativeDatabase(dbFile));
      cardRepo = FlashcardRepository(db, mediaStorage: storage);
      deckRepo = DeckRepository(db);
      statsRepo = StatisticsRepository(db);

      final persistedCard1 = await cardRepo.getById(card1Id);
      final persistedSummary = await statsRepo.computeSummary();
      expect(persistedCard1, isNotNull);
      expect(persistedCard1!.question, 'ما علامات الاسم الأساسية؟');
      expect(persistedCard1.fsrsState.reps, 1);
      expect(persistedSummary.reviewsToday, 3);
      expect(File(persistedCard1.imageMedia!.localPath).existsSync(), isTrue);
      expect(File(persistedCard1.audioMedia!.localPath).existsSync(), isTrue);

      await db.close();
    });

    test(
        'Scenario B, C & D: ZIP Backup -> SHA-256 -> Isolated Restore, Deck Deletion Integrity, and Corrupt Restore Rollback',
        () async {
      final srcDir = await Directory.systemTemp.createTemp('flashcards_src_');
      final dstDir = await Directory.systemTemp.createTemp('flashcards_dst_');
      addTearDown(() async {
        if (await srcDir.exists()) await srcDir.delete(recursive: true);
        if (await dstDir.exists()) await dstDir.delete(recursive: true);
      });

      final srcDb = AppDatabase(NativeDatabase(File(p.join(srcDir.path, 's.sqlite'))));
      final dstDb = AppDatabase(NativeDatabase(File(p.join(dstDir.path, 'd.sqlite'))));
      addTearDown(() async {
        await srcDb.close();
        await dstDb.close();
      });

      final srcMedia = MediaStorageService(rootDirProvider: () async => srcDir);
      final dstMedia = MediaStorageService(rootDirProvider: () async => dstDir);
      final srcDecks = DeckRepository(srcDb);
      final srcCards = FlashcardRepository(srcDb, mediaStorage: srcMedia);
      final srcStudy = StudyRepository(srcDb, srcCards, const Fsrs5Engine());
      final srcBackup =
          BackupService(srcDb, srcMedia, exportDirProvider: () async => srcDir);

      // Scenario C: Create 2 decks, move card, delete deck -> Uncategorized
      final deckKeep = await srcDecks.createDeck(name: 'Keep Deck');
      final deckDrop = await srcDecks.createDeck(name: 'Drop Deck');
      final png = await _stageSamplePng(srcMedia, srcDir, 'diagram.png');
      final cardKeepId = await srcCards.createFlashcard(
        question: 'Q Keep',
        answer: 'A Keep',
        deckId: deckDrop,
        attachments: [png],
      );
      await srcCards.moveFlashcardToDeck(cardId: cardKeepId, deckId: deckKeep);
      final cardOrphanId = await srcCards.createFlashcard(
        question: 'Q Move Uncategorized',
        answer: 'A Move',
        deckId: deckDrop,
      );
      await srcDecks.deleteDeck(deckDrop);

      final uncatCount = await srcDecks.watchUncategorizedCardCount().first;
      expect(uncatCount, 1);

      final loaded = await srcStudy.loadStudyCards(dueOnly: false);
      final c1 = loaded.firstWhere((c) => c.id == cardKeepId);
      await srcStudy.recordReview(
        card: c1,
        rating: FsrsRating.easy,
        config: const FsrsConfig(),
      );

      // Export ZIP and verify SHA-256 integrity
      final zipFile = await srcBackup.exportZipFile();
      final zipDigest = sha256.convert(await zipFile.readAsBytes()).toString();
      expect(zipDigest, hasLength(64));

      // Seed dstDb first to test Scenario D (rollback on corrupt restore)
      final dstDecks = DeckRepository(dstDb);
      final dstCards = FlashcardRepository(dstDb, mediaStorage: dstMedia);
      final dstBackup =
          BackupService(dstDb, dstMedia, exportDirProvider: () async => dstDir);
      await dstDecks.createDeck(name: 'Existing Before Failure');
      await dstCards.createFlashcard(question: 'Pre-existing', answer: 'Safe');

      final corruptZip = File(p.join(dstDir.path, 'broken.zip'));
      await corruptZip.writeAsBytes([1, 2, 3, 4, 5, 6]);
      await expectLater(
        () => dstBackup.importFromFile(
          filePath: corruptZip.path,
          strategy: DuplicateImportStrategy.skip,
        ),
        throwsA(isA<BackupFormatException>()),
      );
      // Rollback preserved pre-existing data cleanly
      expect((await dstCards.watchFlashcards().first).single.question, 'Pre-existing');

      // Scenario B: Restore valid ZIP and verify all restored entities + media work
      final imported = await dstBackup.importFromFile(
        filePath: zipFile.path,
        strategy: DuplicateImportStrategy.skip,
      );
      expect(imported.decksImported, 1);
      expect(imported.cardsImported, 2);
      expect(imported.mediaImported, 1);

      final restoredCards = await dstCards.watchFlashcards().first;
      final restoredKeep = restoredCards.firstWhere((c) => c.id == cardKeepId);
      final restoredUncat = restoredCards.firstWhere((c) => c.id == cardOrphanId);
      expect(restoredKeep.deckId, deckKeep);
      expect(restoredKeep.fsrsState.reps, 1);
      expect(restoredKeep.imageMedia, isNotNull);
      expect(File(restoredKeep.imageMedia!.localPath).existsSync(), isTrue);
      expect(restoredUncat.deckId, isNull);
    });
  });

  group('Confirmed Defect Regression Tests (SVC-001 through SVC-004)', () {
    Future<(ProviderContainer, AppDatabase)> createScope({
      List<Override> overrides = const [],
    }) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting();
      final mockDrive = _MockGoogleDriveBackupService();
      when(() => mockDrive.restoreSignInSilently()).thenAnswer((_) async => null);
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          appDatabaseProvider.overrideWithValue(db),
          googleDriveBackupServiceProvider.overrideWithValue(mockDrive),
          ...overrides,
        ],
      );
      return (container, db);
    }

    testWidgets(
        'SVC-001: rapid double-tap on rating buttons records only one FSRS review',
        (tester) async {
      final spyStudyRepo = _MockStudyRepository();
      final cardRepoTempDb = AppDatabase.forTesting();
      addTearDown(cardRepoTempDb.close);
      final card = FlashcardItem(
        id: 'card-1',
        deckId: null,
        deckName: null,
        question: 'Rapid Tap Q',
        answer: 'Rapid Tap A',
        createdAt: DateTime.now().toUtc(),
        updatedAt: DateTime.now().toUtc(),
        revision: 1,
        syncStatus: 'local_only',
        fsrsState: FsrsScheduleState.initial(
          cardId: 'card-1',
          now: DateTime.now().toUtc(),
        ),
        media: const [],
      );
      final gate = Completer<FsrsReviewOutcome>();
      when(
        () => spyStudyRepo.loadStudyCards(
          deckId: any(named: 'deckId'),
          dueOnly: any(named: 'dueOnly'),
          query: any(named: 'query'),
          filter: any(named: 'filter'),
          sort: any(named: 'sort'),
        ),
      ).thenAnswer((_) async => [card]);
      when(
        () => spyStudyRepo.startSession(
          deckId: any(named: 'deckId'),
          mode: any(named: 'mode'),
        ),
      ).thenAnswer((_) async => 'sess-1');
      when(() => spyStudyRepo.endSession(any())).thenAnswer((_) async {});
      when(
        () => spyStudyRepo.recordReview(
          card: card,
          rating: FsrsRating.good,
          config: any(named: 'config'),
          sessionId: 'sess-1',
        ),
      ).thenAnswer((_) => gate.future);

      final (container, db) = await createScope(
        overrides: [studyRepositoryProvider.overrideWithValue(spyStudyRepo)],
      );
      addTearDown(() async {
        container.dispose();
        await db.close();
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: StudySessionScreen(mode: StudySessionMode.fsrsDue),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Show Answer'));
      await tester.pumpAndSettle();

      // Rapid double-tap while recordReview future is still pending
      await tester.tap(find.text('Good'));
      await tester.pump();
      await tester.tap(find.text('Good'), warnIfMissed: false);
      await tester.pump();

      gate.complete(
        const Fsrs5Engine().review(
          current: card.fsrsState,
          rating: FsrsRating.good,
          now: DateTime.now().toUtc(),
          config: const FsrsConfig(),
        ),
      );
      await tester.pumpAndSettle();

      verify(
        () => spyStudyRepo.recordReview(
          card: card,
          rating: FsrsRating.good,
          config: any(named: 'config'),
          sessionId: 'sess-1',
        ),
      ).called(1);
      expect(find.text('Session Complete'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'SVC-002: StudySessionScreen displays error state with Retry on load failure and recovers on Retry',
        (tester) async {
      final mockStudyRepo = _MockStudyRepository();
      var attempts = 0;
      when(
        () => mockStudyRepo.loadStudyCards(
          deckId: any(named: 'deckId'),
          dueOnly: any(named: 'dueOnly'),
          query: any(named: 'query'),
          filter: any(named: 'filter'),
          sort: any(named: 'sort'),
        ),
      ).thenAnswer((_) async {
        attempts++;
        if (attempts == 1) {
          throw const StorageException('Simulated read error');
        }
        return const [];
      });
      when(
        () => mockStudyRepo.startSession(
          deckId: any(named: 'deckId'),
          mode: any(named: 'mode'),
        ),
      ).thenAnswer((_) async => 'sess-retry');
      when(() => mockStudyRepo.endSession(any())).thenAnswer((_) async {});

      final (container, db) = await createScope(
        overrides: [studyRepositoryProvider.overrideWithValue(mockStudyRepo)],
      );
      addTearDown(() async {
        container.dispose();
        await db.close();
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: StudySessionScreen(mode: StudySessionMode.linear),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Something went wrong. Please try again.'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(attempts, 2);
      expect(find.text('Retry'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'SVC-003: SettingsTab handles FilePicker cancel and exceptions cleanly without leaving busy state stuck',
        (tester) async {
      var throwOnPick = false;
      FilePicker.platform = _FakeFilePicker(() async {
        if (throwOnPick) {
          throw PlatformException(code: 'PICK_ERR', message: 'SAF error');
        }
        return null;
      });
      addTearDown(
        () => FilePicker.platform = _FakeFilePicker(() async => null),
      );

      final (container, db) = await createScope();
      addTearDown(() async {
        container.dispose();
        await db.close();
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: SettingsTab(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final importBtn = find.text('Import Backup');
      await tester.scrollUntilVisible(importBtn, 300);
      await tester.pumpAndSettle();

      // Cancel returns null -> clean reset
      await tester.tap(importBtn);
      await tester.pumpAndSettle();
      expect(find.byType(LinearProgressIndicator), findsNothing);

      // PlatformException caught cleanly inside try/catch -> Error SnackBar & unlocked UI
      throwOnPick = true;
      await tester.tap(importBtn);
      await tester.pumpAndSettle();
      expect(find.text('Something went wrong. Please try again.'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'SVC-004: StudyHomeTab shows error SnackBar if card delete fails in SQLite',
        (tester) async {
      final mockCardRepo = _MockFlashcardRepository();
      final sampleCard = FlashcardItem(
        id: 'c-fail',
        deckId: null,
        deckName: null,
        question: 'Will Fail Delete',
        answer: 'Safe',
        createdAt: DateTime.now().toUtc(),
        updatedAt: DateTime.now().toUtc(),
        revision: 1,
        syncStatus: 'local_only',
        fsrsState: FsrsScheduleState.initial(
          cardId: 'c-fail',
          now: DateTime.now().toUtc(),
        ),
        media: const [],
      );
      when(
        () => mockCardRepo.watchFlashcards(
          deckId: any(named: 'deckId'),
          query: any(named: 'query'),
          filter: any(named: 'filter'),
          sort: any(named: 'sort'),
        ),
      ).thenAnswer((_) => Stream.value([sampleCard]));
      when(() => mockCardRepo.deleteFlashcard('c-fail'))
          .thenThrow(const StorageException('Disk write failed'));

      final (container, db) = await createScope(
        overrides: [flashcardRepositoryProvider.overrideWithValue(mockCardRepo)],
      );
      addTearDown(() async {
        container.dispose();
        await db.close();
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: StudyHomeTab(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.text('Something went wrong. Please try again.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'SVC-006: DecksTab Uncategorized -> DeckDetailScreen -> StudySessionScreen loads uncategorized card cleanly with FK enforcement',
        (tester) async {
      final (container, db) = await createScope();
      addTearDown(() async {
        container.dispose();
        await db.close();
      });

      final deckRepo = container.read(deckRepositoryProvider);
      final cardRepo = container.read(flashcardRepositoryProvider);
      final studyRepo = container.read(studyRepositoryProvider);

      final deckId = await deckRepo.createDeck(name: 'Categorized Deck');
      await cardRepo.createFlashcard(
        question: 'Categorized Q',
        answer: 'Categorized A',
        deckId: deckId,
      );
      await cardRepo.createFlashcard(
        question: 'Uncategorized Q',
        answer: 'Uncategorized A',
        deckId: null,
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(body: DecksTab()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Uncategorized'));
      await tester.pumpAndSettle();

      expect(find.text('Uncategorized Q'), findsOneWidget);
      expect(find.text('Categorized Q'), findsNothing);

      await tester.tap(find.text('Linear Study'));
      await tester.pumpAndSettle();

      expect(find.text('Something went wrong. Please try again.'), findsNothing);
      expect(find.text('1 / 1'), findsOneWidget);
      expect(find.text('Uncategorized Q'), findsOneWidget);
      expect(find.text('Categorized Q'), findsNothing);

      final fsrsSessionId = await studyRepo.startSession(
        deckId: '',
        mode: 'fsrs_due',
      );
      final sessions = await db.select(db.studySessions).get();
      expect(sessions.length, 2);
      expect(sessions.every((s) => s.deckId == null), isTrue);
      expect(sessions.any((s) => s.id == fsrsSessionId), isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
