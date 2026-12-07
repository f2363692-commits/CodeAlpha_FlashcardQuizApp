import 'package:flashcard_quiz_app/app/providers.dart';
import 'package:flashcard_quiz_app/core/database/app_database.dart';
import 'package:flashcard_quiz_app/core/localization/l10n/app_localizations.dart';
import 'package:flashcard_quiz_app/core/motion/motion.dart';
import 'package:flashcard_quiz_app/core/widgets/app_skeletons.dart';
import 'package:flashcard_quiz_app/features/backup/data/google_drive_backup_service.dart';
import 'package:flashcard_quiz_app/features/decks/data/deck_repository.dart';
import 'package:flashcard_quiz_app/features/decks/presentation/decks_tab.dart';
import 'package:flashcard_quiz_app/features/flashcards/data/flashcard_repository.dart';
import 'package:flashcard_quiz_app/features/flashcards/presentation/study_home_tab.dart';
import 'package:flashcard_quiz_app/features/media/presentation/card_media_widgets.dart';
import 'package:flashcard_quiz_app/features/settings/presentation/settings_tab.dart';
import 'package:flashcard_quiz_app/features/statistics/data/statistics_repository.dart';
import 'package:flashcard_quiz_app/features/statistics/presentation/statistics_tab.dart';
import 'package:flashcard_quiz_app/features/study/presentation/study_session_screen.dart';
import 'package:flashcard_quiz_app/features/sync/data/sync_diagnostics_repository.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockGoogleDriveBackupService extends Mock
    implements GoogleDriveBackupService {}

class _MockSyncDiagnosticsRepository extends Mock
    implements SyncDiagnosticsRepository {}

void main() {
  Future<(ProviderContainer, AppDatabase)> createTestScope({
    List<Override> extraOverrides = const [],
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting();
    final mockDrive = _MockGoogleDriveBackupService();
    when(() => mockDrive.restoreSignInSilently()).thenAnswer((_) async => null);
    when(() => mockDrive.signOut()).thenAnswer((_) async {});
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        appDatabaseProvider.overrideWithValue(db),
        googleDriveBackupServiceProvider.overrideWithValue(mockDrive),
        ...extraOverrides,
      ],
    );
    return (container, db);
  }

  testWidgets('StatisticsTab renders Skeleton -> Error+Retry -> Data transition cleanly',
      (tester) async {
    var failFirst = true;
    final (container, db) = await createTestScope(
      extraOverrides: [
        statisticsSummaryProvider.overrideWith((ref) async* {
          if (failFirst) {
            await Future<void>.delayed(const Duration(milliseconds: 40));
            throw StateError('Simulated DB failure');
          }
          yield const StatisticsSummary(
            totalCards: 3,
            totalDecks: 1,
            newCards: 2,
            dueToday: 1,
            overdueCards: 0,
            reviewsToday: 0,
            reviewsLast7Days: 0,
            ratingDistribution: {},
            dailyActivity: [],
          );
        }),
      ],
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
          home: StatisticsTab(),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(StatisticsSkeleton), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.text('Something went wrong. Please try again.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    failFirst = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Overview'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('DecksTab displays created decks and deletes cleanly via HoldToDeleteButton',
      (tester) async {
    final (container, db) = await createTestScope();
    addTearDown(() async {
      container.dispose();
      await db.close();
    });

    await DeckRepository(db).createDeck(name: 'Biology');

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: DecksTab(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Biology'), findsOneWidget);

    // Delete via HoldToDeleteButton inside confirmation dialog
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.byType(HoldToDeleteButton), findsOneWidget);

    final hold = await tester.startGesture(
      tester.getCenter(find.byType(HoldToDeleteButton)),
    );
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 950));
    await hold.up();
    await tester.pumpAndSettle();
    expect(find.text('No decks yet'), findsOneWidget);
  });

  testWidgets('DeckDetailScreen shows DeckDetailSkeleton initially and handles missing media gracefully',
      (tester) async {
    final (container, db) = await createTestScope();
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
          home: DeckDetailScreen(deckId: 'missing-deck', title: 'Sample Deck'),
        ),
      ),
    );
    // StreamBuilder initial waiting frame renders DeckDetailSkeleton
    expect(find.byType(DeckDetailSkeleton), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.text('No flashcards yet'), findsOneWidget);

    // Missing media files show graceful localization fallback without crashing
    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Column(
            children: [
              CardImagePreview(localPath: '/nonexistent/image.png'),
              CardAudioPlayer(
                localPath: '/nonexistent/audio.mp3',
                label: 'sample.mp3',
              ),
            ],
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(find.text('Media file missing on device'), findsNWidgets(2));
  });

  testWidgets('StudySessionScreen shows StudySessionSkeleton initially and completes after deleting last reviewed card',
      (tester) async {
    final (container, db) = await createTestScope();
    addTearDown(() async {
      container.dispose();
      await db.close();
    });

    final repo = FlashcardRepository(db);
    await repo.createFlashcard(question: 'Card 1', answer: 'Ans 1');
    await repo.createFlashcard(question: 'Card 2', answer: 'Ans 2');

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
    expect(find.byType(StudySessionSkeleton), findsOneWidget);

    await tester.pumpAndSettle();
    await tester.tap(find.text('Show Answer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Good'));
    await tester.pumpAndSettle();

    // Delete remaining card after 1 reviewed -> Session Complete (DEF-010)
    await tester.tap(find.byTooltip('Delete Card'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Session Complete'), findsOneWidget);
  });

  testWidgets('SettingsTab SlideToConfirm clears all local SQLite data cleanly',
      (tester) async {
    final mockDiagnostics = _MockSyncDiagnosticsRepository();
    late final AppDatabase dbRef;
    final (container, db) = await createTestScope(
      extraOverrides: [
        syncDiagnosticsRepositoryProvider.overrideWithValue(mockDiagnostics),
      ],
    );
    dbRef = db;
    when(() => mockDiagnostics.clearAllLocalData()).thenAnswer((_) async {
      await dbRef.delete(dbRef.flashcards).go();
    });
    addTearDown(() async {
      container.dispose();
      await db.close();
    });

    final repo = FlashcardRepository(db);
    await repo.createFlashcard(question: 'Keep?', answer: 'No');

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

    final clearBtn = find.text('Reset All Local Data');
    await tester.scrollUntilVisible(clearBtn, 300);
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    await tester.tap(clearBtn);
    await tester.pumpAndSettle();

    expect(find.byType(SlideToConfirm), findsOneWidget);
    final sliderWidth = tester.getSize(find.byType(SlideToConfirm)).width;
    await tester.drag(find.byType(SlideToConfirm), Offset(sliderWidth, 0));
    await tester.pumpAndSettle();

    verify(() => mockDiagnostics.clearAllLocalData()).called(1);
    expect(await db.select(db.flashcards).get(), isEmpty);
  });

  testWidgets(
      'SettingsTab SlideToConfirm incomplete drag and cancel preserve local SQLite data',
      (tester) async {
    final mockDiagnostics = _MockSyncDiagnosticsRepository();
    final (container, db) = await createTestScope(
      extraOverrides: [
        syncDiagnosticsRepositoryProvider.overrideWithValue(mockDiagnostics),
      ],
    );
    when(() => mockDiagnostics.clearAllLocalData()).thenAnswer((_) async {});
    addTearDown(() async {
      container.dispose();
      await db.close();
    });

    final repo = FlashcardRepository(db);
    await repo.createFlashcard(question: 'Keep safe', answer: 'Yes');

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

    final clearBtn = find.text('Reset All Local Data');
    await tester.scrollUntilVisible(clearBtn, 300);
    await tester.pumpAndSettle();
    await tester.tap(clearBtn);
    await tester.pumpAndSettle();

    // Small incomplete drag should snap back without confirming
    await tester.drag(find.byType(SlideToConfirm), const Offset(40, 0));
    await tester.pumpAndSettle();
    verifyNever(() => mockDiagnostics.clearAllLocalData());

    // Cancel dialog leaves local records intact
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    verifyNever(() => mockDiagnostics.clearAllLocalData());
    expect(await db.select(db.flashcards).get(), hasLength(1));
  });

  testWidgets(
      'DecksTab create, cancel, and edit dialog manages controllers cleanly without duplicate saves',
      (tester) async {
    final (container, db) = await createTestScope();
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
          home: DecksTab(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Open Create Deck dialog, type text, then cancel and verify clean disposal
    await tester.tap(find.byIcon(Icons.create_new_folder_outlined));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Abandoned');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await db.select(db.decks).get(), isEmpty);

    // Reopen Create Deck dialog and double-tap Save quickly; only 1 deck created
    await tester.tap(find.byIcon(Icons.create_new_folder_outlined));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Biology');
    await tester.enterText(find.byType(TextFormField).at(1), 'Cell notes');
    final saveBtn = find.widgetWithText(FilledButton, 'Save');
    await tester.tap(saveBtn);
    await tester.tap(saveBtn, warnIfMissed: false);
    await tester.pumpAndSettle();

    var allDecks = await db.select(db.decks).get();
    expect(allDecks, hasLength(1));
    expect(allDecks.first.name, 'Biology');
    expect(find.text('Biology'), findsOneWidget);

    // Reopen as Edit Deck dialog, update name & description, save cleanly
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).at(0), 'Molecular Bio');
    await tester.enterText(find.byType(TextFormField).at(1), 'Updated');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    allDecks = await db.select(db.decks).get();
    expect(allDecks, hasLength(1));
    expect(allDecks.first.name, 'Molecular Bio');
    expect(allDecks.first.description, 'Updated');
    expect(tester.takeException(), isNull);
  });

  testWidgets('FND-002: StudyHomeTab hides misleading Pending Sync badges on cards',
      (tester) async {
    final (container, db) = await createTestScope();
    addTearDown(() async {
      container.dispose();
      await db.close();
    });

    final deckRepo = DeckRepository(db);
    final deckId = await deckRepo.createDeck(name: 'Physics');
    final repo = FlashcardRepository(db);
    await repo.createFlashcard(
      question: 'Newton 2nd Law',
      answer: 'F = ma',
      deckId: deckId,
    );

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

    expect(find.text('Newton 2nd Law'), findsOneWidget);
    expect(find.text('Physics'), findsOneWidget);
    expect(find.text('Pending Sync'), findsNothing);
    expect(find.text('Synced'), findsNothing);
    expect(find.byIcon(Icons.cloud_upload_outlined), findsNothing);
  });

  testWidgets('FND-006: StatisticsTab renders 0 baseline tick cleanly inside narrow LTR and RTL bounds',
      (tester) async {
    final (container, db) = await createTestScope();
    addTearDown(() async {
      container.dispose();
      await db.close();
    });

    for (final locale in const [Locale('en'), Locale('ar')]) {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(320, 640)),
            child: MaterialApp(
              locale: locale,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: const SizedBox(
                width: 320,
                child: StatisticsTab(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final chartFinder = find.byType(BarChart);
      await tester.scrollUntilVisible(
        chartFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(chartFinder, findsOneWidget);
      final chartRect = tester.getRect(chartFinder);
      final zeroTickFinder = find.descendant(
        of: chartFinder,
        matching: find.text('0'),
      );
      expect(zeroTickFinder, findsWidgets);
      final zeroRect = tester.getRect(zeroTickFinder.first);
      expect(zeroRect.top, greaterThanOrEqualTo(chartRect.top));
      expect(zeroRect.bottom, lessThanOrEqualTo(chartRect.bottom + 2));
      expect(zeroRect.left, greaterThanOrEqualTo(chartRect.left - 1));
      expect(zeroRect.right, lessThanOrEqualTo(chartRect.right + 1));
      expect(tester.takeException(), isNull);
    }
  });
}
