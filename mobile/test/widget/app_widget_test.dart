import 'package:flashcard_quiz_app/app/app.dart';
import 'package:flashcard_quiz_app/app/providers.dart';
import 'package:flashcard_quiz_app/core/database/app_database.dart';
import 'package:flashcard_quiz_app/core/localization/l10n/app_localizations.dart';
import 'package:flashcard_quiz_app/features/backup/data/google_drive_backup_service.dart';
import 'package:flashcard_quiz_app/features/flashcards/data/flashcard_repository.dart';
import 'package:flashcard_quiz_app/features/study/presentation/study_session_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockGoogleDriveBackupService extends Mock
    implements GoogleDriveBackupService {}

void main() {
  Future<(ProviderContainer, AppDatabase)> createTestScope() async {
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
      ],
    );
    return (container, db);
  }

  testWidgets('CodeAlpha study flow: Show Answer, Previous/Next bounds, hide on move',
      (tester) async {
    final (container, db) = await createTestScope();
    addTearDown(() async {
      container.dispose();
      await db.close();
    });

    final repo = FlashcardRepository(db);
    await repo.createFlashcard(question: 'Q1', answer: 'A1');
    await repo.createFlashcard(question: 'Q2', answer: 'A2');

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

    // First card shown, answer hidden initially (BR-06)
    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.text('Show Answer'), findsOneWidget);

    // Previous disabled on first card (BR-08)
    final prevButton = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Previous'),
    );
    expect(prevButton.onPressed, isNull);

    // Tap Show Answer -> reveals answer
    await tester.tap(find.text('Show Answer'));
    await tester.pumpAndSettle();
    expect(find.text('Show Answer'), findsNothing);

    // Tap Next -> moves to card 2 and hides answer again (BR-07)
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.text('Show Answer'), findsOneWidget);

    // Next disabled on last card (BR-08)
    final nextButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Next'),
    );
    expect(nextButton.onPressed, isNull);
  });

  testWidgets('Arabic RTL and English LTR switch preserves card content (BR-13, NFR-11)',
      (tester) async {
    final (container, db) = await createTestScope();
    addTearDown(() async {
      container.dispose();
      await db.close();
    });

    final repo = FlashcardRepository(db);
    await repo.createFlashcard(
      question: 'What is Flutter?',
      answer: 'UI toolkit',
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const FlashcardQuizApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('What is Flutter?'), findsOneWidget);

    // Switch to Arabic (RTL)
    await container
        .read(settingsControllerProvider.notifier)
        .setLocaleCode('ar');
    await tester.pumpAndSettle();

    expect(find.text('تطبيق البطاقات التعليمية'), findsOneWidget);
    expect(find.text('What is Flutter?'), findsOneWidget);

    final ctx = tester.element(find.text('تطبيق البطاقات التعليمية'));
    expect(Directionality.of(ctx), TextDirection.rtl);
  });

  testWidgets('Add Card validation prevents empty trimmed fields (BR-01)',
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

    // Open Add Card form
    await tester.tap(find.text('Add Card').first);
    await tester.pumpAndSettle();

    // Try saving empty form
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('Question cannot be empty.'), findsOneWidget);
    expect(find.text('Answer cannot be empty.'), findsOneWidget);
  });

  testWidgets('DEF-002 FSRS re-queued Again card uses updated state on Good',
      (tester) async {
    final (container, db) = await createTestScope();
    addTearDown(() async {
      container.dispose();
      await db.close();
    });

    final repo = FlashcardRepository(db);
    await repo.createFlashcard(question: 'FSRS Q', answer: 'FSRS A');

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

    // First pass: Show Answer -> Again
    await tester.tap(find.text('Show Answer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Again'));
    await tester.pumpAndSettle();

    // Card is re-queued in the same session; Show Answer -> Good
    expect(find.text('FSRS Q'), findsOneWidget);
    await tester.tap(find.text('Show Answer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Good'));
    await tester.pumpAndSettle();

    expect(find.text('Session Complete'), findsOneWidget);

    final logs = await db.select(db.reviewLogs).get();
    expect(logs.length, 2);
    expect(logs[0].stateBefore, 0); // New
    expect(logs[0].stateAfter, 1); // Learning
    expect(logs[1].stateBefore, 1); // Learning (NOT stale 0/New!)

    final fsrsState = await db.select(db.fsrsStates).getSingle();
    expect(fsrsState.reps, 2);
  });

  testWidgets('FND-001: fsrsDue hides disabled Previous/Next before Show Answer while linear preserves navigation',
      (tester) async {
    final (container, db) = await createTestScope();
    addTearDown(() async {
      container.dispose();
      await db.close();
    });

    final repo = FlashcardRepository(db);
    await repo.createFlashcard(question: 'Due Q1', answer: 'Due A1');
    await repo.createFlashcard(question: 'Due Q2', answer: 'Due A2');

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

    // Before Show Answer in fsrsDue mode, Previous and Next must not appear.
    expect(find.text('Show Answer'), findsOneWidget);
    expect(find.text('Previous'), findsNothing);
    expect(find.text('Next'), findsNothing);

    // After Show Answer, FSRS rating buttons appear (still no Previous/Next).
    await tester.tap(find.text('Show Answer'));
    await tester.pumpAndSettle();
    expect(find.text('Again'), findsOneWidget);
    expect(find.text('Good'), findsOneWidget);
    expect(find.text('Previous'), findsNothing);
    expect(find.text('Next'), findsNothing);
  });
}
