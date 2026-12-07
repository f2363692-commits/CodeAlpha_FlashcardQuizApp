import 'dart:io';

import 'package:drift/native.dart';
import 'package:flashcard_quiz_app/app/app.dart';
import 'package:flashcard_quiz_app/app/providers.dart';
import 'package:flashcard_quiz_app/core/database/app_database.dart';
import 'package:flashcard_quiz_app/features/extraction/data/unified_extraction_pipeline.dart';
import 'package:flashcard_quiz_app/features/flashcards/data/flashcard_repository.dart';
import 'package:flashcard_quiz_app/features/interactive_quiz/data/interactive_quiz_repository.dart';
import 'package:flashcard_quiz_app/features/interactive_quiz/domain/quiz_models.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_knowledge_repository.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_storage_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Phase 7 Interactive Quiz — All 6 Types, Remediation, Offline & FSRS-5 Isolation', () {
    late Directory tempDir;
    late AppDatabase db;
    late InteractiveQuizRepository quizRepo;
    late FlashcardRepository flashcardRepo;
    late DocumentKnowledgeRepository docRepo;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('phase7_quiz_');
      db = AppDatabase(NativeDatabase.memory());
      quizRepo = InteractiveQuizRepository(db);
      flashcardRepo = FlashcardRepository(db);
      docRepo = DocumentKnowledgeRepository(
        db,
        DocumentStorageService(rootDirProvider: () async => tempDir),
        const UnifiedExtractionPipeline(),
      );
    });

    tearDown(() async {
      await db.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test(
      'grades all 6 question types offline, persists attempts, creates remediation quiz on missed items, generates from document, and NEVER modifies FSRS-5 or ReviewLogs',
      () async {
        // 1. Seed a flashcard to verify FSRS-5 & ReviewLogs remain 100% untouched
        final cardId = await flashcardRepo.createFlashcard(
          question: 'What is WAL?',
          answer: 'Write-Ahead Logging',
        );
        final initialFsrs = await (db.select(db.fsrsStates)
              ..where((s) => s.cardId.equals(cardId)))
            .getSingle();

        // 2. Create a 6-question quiz covering ALL 6 required types (bilingual AR+EN)
        final questions = <QuizQuestionItem>[
          const QuizQuestionItem(
            id: 'q1-mcq',
            quizId: '',
            orderIndex: 0,
            questionType: QuizQuestionType.mcq,
            prompt: 'Which key enforces referential integrity?',
            payload: {'options': ['Primary Key', 'Foreign Key', 'Hash Index']},
            correctAnswer: 'Foreign Key',
            explanation: 'Foreign keys reference primary keys across tables.',
          ),
          const QuizQuestionItem(
            id: 'q2-tf',
            quizId: '',
            orderIndex: 1,
            questionType: QuizQuestionType.trueFalse,
            prompt: 'المفتاح الأساسي لا يقبل القيم الفارغة.',
            payload: {'options': ['صح', 'خطأ']},
            correctAnswer: 'صح',
            explanation: 'المفتاح الأساسي يضمن فرادة الصفوف ومنع القيم الفارغة.',
          ),
          const QuizQuestionItem(
            id: 'q3-blank',
            quizId: '',
            orderIndex: 2,
            questionType: QuizQuestionType.fillBlank,
            prompt: 'SQLite ___ mode enables concurrent reads during writes.',
            payload: {},
            correctAnswer: 'WAL',
            explanation: 'WAL stands for Write-Ahead Logging.',
          ),
          const QuizQuestionItem(
            id: 'q4-match',
            quizId: '',
            orderIndex: 3,
            questionType: QuizQuestionType.matching,
            prompt: 'Match each SQL constraint to its role.',
            payload: {
              'left': ['PRIMARY KEY', 'FOREIGN KEY'],
              'right': ['Unique row ID', 'Referential integrity'],
            },
            correctAnswer: {
              'PRIMARY KEY': 'Unique row ID',
              'FOREIGN KEY': 'Referential integrity',
            },
            explanation: 'Primary keys identify rows; foreign keys link tables.',
          ),
          const QuizQuestionItem(
            id: 'q5-order',
            quizId: '',
            orderIndex: 4,
            questionType: QuizQuestionType.ordering,
            prompt: 'Order the normal forms from first to third.',
            payload: {'items': ['3NF', '1NF', '2NF']},
            correctAnswer: ['1NF', '2NF', '3NF'],
            explanation: 'Normalization proceeds 1NF -> 2NF -> 3NF.',
          ),
          const QuizQuestionItem(
            id: 'q6-short',
            quizId: '',
            orderIndex: 5,
            questionType: QuizQuestionType.shortAnswer,
            prompt: 'What does photosynthesis produce?',
            payload: {},
            correctAnswer: 'glucose and oxygen',
            explanation: 'Chloroplasts produce glucose and oxygen.',
          ),
        ];

        final quizId = await quizRepo.createQuiz(
          title: 'Comprehensive 6-Type Quiz',
          questions: questions,
          difficulty: 'medium',
          timerSeconds: 300,
        );

        // 3. Submit attempt: 4 correct, 2 incorrect (q4-match & q5-order missed)
        final attempt = await quizRepo.submitAttempt(
          quizId: quizId,
          durationSeconds: 95,
          userAnswersByQuestionId: <String, Object?>{
            'q1-mcq': 'Foreign Key',
            'q2-tf': 'صحيح', // Arabic synonym accepted
            'q3-blank': 'wal', // case-insensitive normalized
            'q4-match': {
              'PRIMARY KEY': 'Referential integrity',
              'FOREIGN KEY': 'Unique row ID',
            }, // swapped -> wrong
            'q5-order': ['2NF', '1NF', '3NF'], // wrong order
            'q6-short': 'It produces glucose and oxygen in plants', // >=70% token coverage -> right
          },
        );

        expect(attempt.totalQuestions, equals(6));
        expect(attempt.correctCount, equals(4));
        expect(attempt.scorePercent, closeTo(66.666, 0.1));
        expect(attempt.incorrectQuestionIds, equals(<String>['q4-match', 'q5-order']));

        // Verify persisted attempt in SQLite
        final persistedAttempts = await quizRepo.getAttemptsForQuiz(quizId);
        expect(persistedAttempts.length, equals(1));
        expect(persistedAttempts.single.durationSeconds, equals(95));

        // 4. Create targeted Remediation Quiz from missed items ONLY
        final remQuizId = await quizRepo.createRemediationQuizFromAttempt(attempt.id);
        expect(remQuizId, isNotNull);
        final remQuestions = await quizRepo.getQuestions(remQuizId!);
        expect(remQuestions.length, equals(2));
        expect(
          remQuestions.map((q) => q.questionType).toSet(),
          equals(<QuizQuestionType>{
            QuizQuestionType.matching,
            QuizQuestionType.ordering,
          }),
        );

        // 5. Verify read-only weakness summary for AI Study Assistant
        final weakness = await quizRepo.getWeaknessSummary();
        expect(weakness.totalAttempts, equals(1));
        expect(weakness.weakQuestionTypes[QuizQuestionType.matching], equals(1));
        expect(weakness.weakQuestionTypes[QuizQuestionType.ordering], equals(1));

        // 6. Generate offline quiz directly from a Knowledge Base document
        final mdFile = File(p.join(tempDir.path, 'networking.md'))
          ..writeAsStringSync(
            'TCP guarantees reliable ordered packet delivery.\n\n'
            'UDP provides low latency connectionless datagrams.\n\n'
            'DNS translates domain names into IP addresses.\n',
          );
        final imported =
            await docRepo.importAndExtractDocument(sourcePath: mdFile.path);
        final docQuizId = await quizRepo.generateOfflineQuizFromDocument(
          documentId: imported.documentId,
          difficulty: 'hard',
          timerSeconds: 180,
        );
        final docQuizQuestions = await quizRepo.getQuestions(docQuizId);
        expect(docQuizQuestions, isNotEmpty);
        expect(docQuizQuestions.first.sourceDocumentId, equals(imported.documentId));

        // 7. CRITICAL ISOLATION CHECK: FSRS-5 & ReviewLogs MUST be 100% untouched!
        final reviewLogsCount = (await db.select(db.reviewLogs).get()).length;
        expect(reviewLogsCount, equals(0));
        final fsrsAfter = await (db.select(db.fsrsStates)
              ..where((s) => s.cardId.equals(cardId)))
            .getSingle();
        expect(fsrsAfter.reps, equals(initialFsrs.reps));
        expect(fsrsAfter.stability, equals(initialFsrs.stability));
        expect(fsrsAfter.dueAt, equals(initialFsrs.dueAt));
      },
    );
  });

  group('Phase 7 Final 5-Section AppShell Navigation (LTR & RTL)', () {
    testWidgets(
      'navigates cleanly across all 5 primary sections and preserves Decks, Stats, and Settings access on narrow screens',
      (tester) async {
        SharedPreferences.setMockInitialValues(const <String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final db = AppDatabase(NativeDatabase.memory());
        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            appDatabaseProvider.overrideWithValue(db),
          ],
        );
        addTearDown(() async {
          container.dispose();
          await db.close();
        });

        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const FlashcardQuizApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Verify 5 primary NavigationBar destinations exist
        expect(find.byType(NavigationDestination), findsNWidgets(5));

        // Verify 1-tap access to Decks, Statistics, and Settings inside Flashcards hub
        expect(find.widgetWithText(ChoiceChip, 'Decks'), findsOneWidget);
        expect(find.widgetWithText(ChoiceChip, 'Statistics'), findsOneWidget);
        expect(find.widgetWithText(ChoiceChip, 'Settings'), findsOneWidget);

        // Tap through Decks, Statistics, Settings to verify 1-tap legacy access
        await tester.tap(find.widgetWithText(ChoiceChip, 'Decks'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.widgetWithText(ChoiceChip, 'Statistics'),
        );
        await tester.tap(find.widgetWithText(ChoiceChip, 'Statistics'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Settings'));
        await tester.tap(find.widgetWithText(ChoiceChip, 'Settings'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Study'));
        await tester.tap(find.widgetWithText(ChoiceChip, 'Study'));
        await tester.pumpAndSettle();

        // Navigate across all 4 new AI/Quiz primary tabs cleanly
        await tester.tap(find.text('Generator'));
        await tester.pumpAndSettle();
        expect(find.text('AI Flashcard Generator'), findsOneWidget);

        await tester.tap(find.text('Assistant'));
        await tester.pumpAndSettle();
        expect(find.text('AI Study Assistant'), findsOneWidget);

        await tester.tap(find.text('Quiz'));
        await tester.pumpAndSettle();
        expect(find.text('Interactive Quiz'), findsOneWidget);

        await tester.tap(find.text('AI Chat'));
        await tester.pumpAndSettle();
        expect(find.text('AI Chat'), findsWidgets);

        // Unmount widget tree and flush Drift StreamQueryStore zero-duration close timers
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
      },
    );

    testWidgets(
      'Arabic RTL layout renders all 5 primary tabs and mixed AR/EN content with zero overflow on 360x780',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final db = AppDatabase(NativeDatabase.memory());
        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            appDatabaseProvider.overrideWithValue(db),
          ],
        );
        await container
            .read(settingsControllerProvider.notifier)
            .setLocaleCode('ar');
        addTearDown(() async {
          container.dispose();
          await db.close();
        });

        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const FlashcardQuizApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Confirm RTL directionality is active
        final dir = Directionality.of(
          tester.element(find.byType(NavigationBar)),
        );
        expect(dir, TextDirection.rtl);

        // Navigate across Arabic primary tabs with zero layout overflow
        await tester.tap(find.text('المولّد'));
        await tester.pumpAndSettle();
        expect(find.text('مولّد البطاقات الذكي'), findsOneWidget);

        await tester.tap(find.text('المساعد'));
        await tester.pumpAndSettle();
        expect(find.text('مساعد الدراسة الذكي'), findsOneWidget);

        await tester.tap(find.text('اختبار'));
        await tester.pumpAndSettle();
        expect(find.text('الاختبار التفاعلي'), findsOneWidget);

        await tester.tap(find.text('المحادثة'));
        await tester.pumpAndSettle();
        expect(find.text('المحادثة الذكية'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
      },
    );
  });
}
