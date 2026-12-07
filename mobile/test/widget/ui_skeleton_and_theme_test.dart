import 'dart:async';

import 'package:flashcard_quiz_app/app/app.dart';
import 'package:flashcard_quiz_app/app/providers.dart';
import 'package:flashcard_quiz_app/core/database/app_database.dart';
import 'package:flashcard_quiz_app/core/localization/l10n/app_localizations.dart';
import 'package:flashcard_quiz_app/core/theme/app_theme.dart';
import 'package:flashcard_quiz_app/core/widgets/app_skeletons.dart';
import 'package:flashcard_quiz_app/core/widgets/shimmer_skeleton.dart';
import 'package:flashcard_quiz_app/features/backup/data/google_drive_backup_service.dart';
import 'package:flashcard_quiz_app/features/decks/domain/deck_item.dart';
import 'package:flashcard_quiz_app/features/decks/presentation/decks_tab.dart';
import 'package:flashcard_quiz_app/features/flashcards/data/flashcard_repository.dart';
import 'package:flashcard_quiz_app/features/flashcards/domain/flashcard_item.dart';
import 'package:flashcard_quiz_app/features/flashcards/presentation/flashcard_form_screen.dart';
import 'package:flashcard_quiz_app/features/flashcards/presentation/study_home_tab.dart';
import 'package:flashcard_quiz_app/features/statistics/data/statistics_repository.dart';
import 'package:flashcard_quiz_app/features/statistics/presentation/statistics_tab.dart';
import 'package:flashcard_quiz_app/features/study/presentation/study_session_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockGoogleDriveBackupService extends Mock
    implements GoogleDriveBackupService {}

void main() {
  Future<(ProviderContainer, AppDatabase)> createTestScope({
    List<Override> extraOverrides = const [],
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
        ...extraOverrides,
      ],
    );
    return (container, db);
  }

  test('Dark and Light SkeletonTheme tokens use calibrated neutrals', () {
    expect(SkeletonTheme.dark.baseColor, Colors.grey.shade800);
    expect(SkeletonTheme.dark.highlightColor, Colors.grey.shade700);
    expect(
      AppTheme.dark().extension<SkeletonTheme>()?.baseColor,
      Colors.grey.shade800,
    );
    expect(
      AppTheme.dark().extension<SkeletonTheme>()?.highlightColor,
      Colors.grey.shade700,
    );
    expect(
      AppTheme.light().extension<SkeletonTheme>()?.baseColor,
      SkeletonTheme.light.baseColor,
    );
  });

  testWidgets('StudyHome, Decks, and Statistics render screen-specific Skeletons while loading',
      (tester) async {
    final cardsController = StreamController<List<FlashcardItem>>();
    final decksController = StreamController<List<DeckItem>>();
    final statsController = StreamController<StatisticsSummary>();

    final (container, db) = await createTestScope(
      extraOverrides: [
        filteredFlashcardsProvider.overrideWith((ref) => cardsController.stream),
        decksStreamProvider.overrideWith((ref) => decksController.stream),
        statisticsSummaryProvider.overrideWith((ref) => statsController.stream),
      ],
    );
    addTearDown(() async {
      await cardsController.close();
      await decksController.close();
      await statsController.close();
      container.dispose();
      await db.close();
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.dark(),
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const StudyHomeTab(),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(StudyHomeCardsSkeleton), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(ShimmerEffect), findsOneWidget);

    cardsController.add(const []);
    await tester.pumpAndSettle();
    expect(find.byType(StudyHomeCardsSkeleton), findsNothing);
    expect(find.text('No flashcards yet'), findsOneWidget);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.dark(),
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const DecksTab(),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(DecksListSkeleton), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.dark(),
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const StatisticsTab(),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(StatisticsSkeleton), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('Dark Mode switch in Settings updates active ThemeMode and persists preference',
      (tester) async {
    final (container, db) = await createTestScope();
    addTearDown(() async {
      container.dispose();
      await db.close();
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const FlashcardQuizApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    expect(find.text('Dark Mode'), findsOneWidget);
    await tester.tap(find.text('Dark Mode'));
    await tester.pumpAndSettle();

    expect(container.read(settingsControllerProvider).themeMode, ThemeMode.dark);
    final prefs = container.read(sharedPreferencesProvider);
    expect(prefs.getString('pref_theme_mode'), 'dark');
  });

  testWidgets('StudyHome search controller clears cleanly and Edit/Delete card works in UI',
      (tester) async {
    final (container, db) = await createTestScope();
    addTearDown(() async {
      container.dispose();
      await db.close();
    });

    final repo = FlashcardRepository(db);
    await repo.createFlashcard(question: 'Alpha Question', answer: 'Alpha Ans');

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const FlashcardQuizApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Enter search mismatch and tap Reset Filters (All button in empty state)
    await tester.enterText(find.byType(TextField), 'Nonexistent');
    await tester.pumpAndSettle();
    expect(find.text('No matching cards'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'All'));
    await tester.pumpAndSettle();
    expect(find.text('Alpha Question'), findsOneWidget);
    final searchField = tester.widget<TextField>(find.byType(TextField));
    expect(searchField.controller?.text, isEmpty);

    // Edit card through popup menu
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextFormField).first,
      'Alpha Question Edited',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Alpha Question Edited'), findsOneWidget);

    // Delete card through popup menu
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('No flashcards yet'), findsOneWidget);
  });

  testWidgets('Linear StudySession Hide Answer toggle and Form PopScope discard guard',
      (tester) async {
    final (container, db) = await createTestScope();
    addTearDown(() async {
      container.dispose();
      await db.close();
    });

    final repo = FlashcardRepository(db);
    final cardId = await repo.createFlashcard(
      question: 'Only Q',
      answer: 'Only A',
    );
    final card = (await repo.getById(cardId))!;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: StudySessionScreen(
            mode: StudySessionMode.linear,
            initialCardId: card.id,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Show Answer'));
    await tester.pumpAndSettle();
    expect(find.text('Only A'), findsOneWidget);
    expect(find.text('Hide Answer'), findsOneWidget);

    await tester.tap(find.text('Hide Answer'));
    await tester.pumpAndSettle();
    expect(find.text('Show Answer'), findsOneWidget);

    // Test FlashcardFormScreen dirty PopScope discard confirmation
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: FlashcardFormScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).first, 'Unsaved edit');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Discard unsaved changes?'), findsOneWidget);
  });
}
