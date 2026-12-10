import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flashcard_quiz_app/app/providers.dart';
import 'package:flashcard_quiz_app/core/database/app_database.dart';
import 'package:flashcard_quiz_app/features/ai_chat/presentation/ai_chat_tab.dart';
import 'package:flashcard_quiz_app/features/ai_generator/domain/ai_flashcard_models.dart';
import 'package:flashcard_quiz_app/features/ai_generator/presentation/ai_draft_review_screen.dart';
import 'package:flashcard_quiz_app/features/ai_generator/presentation/ai_generator_tab.dart';
import 'package:flashcard_quiz_app/features/extraction/data/unified_extraction_pipeline.dart';
import 'package:flashcard_quiz_app/features/interactive_quiz/data/interactive_quiz_repository.dart';
import 'package:flashcard_quiz_app/features/interactive_quiz/domain/quiz_models.dart';
import 'package:flashcard_quiz_app/features/interactive_quiz/presentation/quiz_runner_screen.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_knowledge_repository.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_storage_service.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/presentation/document_import_actions.dart';
import 'package:flashcard_quiz_app/features/ocr_stt/data/hybrid_ocr_service.dart';
import 'package:flashcard_quiz_app/features/ocr_stt/data/pdf_page_rasterizer.dart';
import 'package:flashcard_quiz_app/features/ocr_stt/domain/ocr_stt_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpUi(WidgetTester tester) async {
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 120));
}

Future<void> _pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  int maxAttempts = 25,
}) async {
  for (var i = 0; i < maxAttempts; i++) {
    if (finder.evaluate().isNotEmpty) return;
    await _pumpUi(tester);
  }
}

Widget _wrapApp({
  required Widget child,
  required Locale locale,
  ThemeMode themeMode = ThemeMode.light,
}) {
  return MaterialApp(
    locale: locale,
    supportedLocales: const [Locale('en'), Locale('ar')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    themeMode: themeMode,
    theme: ThemeData.light(useMaterial3: true),
    darkTheme: ThemeData.dark(useMaterial3: true),
    home: child,
  );
}

void main() {
  test('DocumentImportActions exposes localized status labels and OCR detection', () {
    expect(
      DocumentImportActions.localizedExtractionStatus('completed', true),
      'جاهز',
    );
    expect(
      DocumentImportActions.localizedExtractionStatus('completed', false),
      'Ready',
    );
    expect(
      DocumentImportActions.localizedExtractionStatus('needs_ocr', true),
      'يحتاج OCR',
    );
    expect(
      DocumentImportActions.localizedExtractionStatus('partial', false),
      'Partial',
    );
    expect(
      DocumentImportActions.localizedExtractionStatus('low_quality', true),
      'جودة منخفضة',
    );
    expect(
      DocumentImportActions.isPdfNeedingOcr('.pdf', 'needs_ocr'),
      isTrue,
    );
    expect(
      DocumentImportActions.isPdfNeedingOcr('pdf', 'partial'),
      isTrue,
    );
    expect(
      DocumentImportActions.isPdfNeedingOcr('.pdf', 'completed'),
      isFalse,
    );
    expect(
      DocumentImportActions.isPdfNeedingOcr('.docx', 'needs_ocr'),
      isFalse,
    );
  });

  testWidgets(
    'AiDraftReviewScreen localizes completely in Arabic RTL and renders cleanly across 320x640, 360x780, and 412x915 viewports',
    timeout: const Timeout(Duration(seconds: 30)),
    (tester) async {
      final drafts = <AiFlashcardDraft>[
        const AiFlashcardDraft(
          draftId: 'd-ar-1',
          cardType: AiCardType.definition,
          question: 'ما هو مفهوم التغليف (Encapsulation) في البرمجة كائنية التوجه؟',
          answer: 'تجميع البيانات والدوال المرتبطة بها داخل كائن وحماية الحالة الداخلية.',
          explanation: 'يمنع التغليف التعديل العشوائي على الخصائص الحساسة.',
          options: <String>['التغليف', 'الوراثة'],
          difficulty: 'medium',
          language: 'mixed',
          documentId: 'doc-1',
          chunkId: 'chunk-1',
          documentTitleSnapshot: 'محاضرة_الهندسة.pdf',
          documentSha256Snapshot: 'abc123',
          sourceLocatorJson: '{"page":1}',
          sourceQuote: 'يجمع التغليف البيانات والسلوك مع إخفاء التفاصيل.',
        ),
      ];

      final viewports = <Size>[
        const Size(320, 640),
        const Size(360, 780),
        const Size(412, 915),
      ];

      for (final size in viewports) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          _wrapApp(
            locale: const Locale('ar'),
            themeMode: size.width == 320 ? ThemeMode.dark : ThemeMode.light,
            child: AiDraftReviewScreen(
              initialDrafts: drafts,
              qaRejections: const <AiQaRejection>[],
              modelDisplayName: 'التوليد المحلي (Offline)',
              onApproveAndSave: (items) async =>
                  items.map((e) => e.draftId).toList(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('مراجعة البطاقات المولّدة'), findsOneWidget);
        expect(find.text('حفظ (1)'), findsOneWidget);
        expect(find.textContaining('الشرح:'), findsOneWidget);
        expect(find.textContaining('المصدر (محاضرة_الهندسة.pdf):'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }

      // Open Edit dialog in Arabic and verify localized labels & buttons
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      expect(find.text('تعديل البطاقة الذكية'), findsOneWidget);
      expect(find.text('السؤال'), findsOneWidget);
      expect(find.text('الإجابة'), findsOneWidget);
      expect(find.text('الشرح'), findsOneWidget);
      expect(find.text('إلغاء'), findsOneWidget);
      expect(find.text('تطبيق'), findsOneWidget);
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();

      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    },
  );

  testWidgets(
    'AiGeneratorTab shows localized status badges and asks confirmation before deleting a document',
    timeout: const Timeout(Duration(seconds: 30)),
    (tester) async {
      final setup = await tester.runAsync(() async {
        SharedPreferences.setMockInitialValues(const <String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final db = AppDatabase(NativeDatabase.memory());
        final tmpDir = await Directory.systemTemp.createTemp('ai_gen_closure_');
        final docRepo = DocumentKnowledgeRepository(
          db,
          DocumentStorageService(rootDirProvider: () async => tmpDir),
          const UnifiedExtractionPipeline(),
        );
        await db.into(db.documents).insert(
              DocumentsCompanion.insert(
                id: 'doc-needs-ocr',
                title: 'Scanned_Lecture.pdf',
                originalName: 'Scanned_Lecture.pdf',
                fileExt: '.pdf',
                mimeType: 'application/pdf',
                checksumSha256: 'sha-needs-ocr',
                sizeBytes: 1024,
                localPath: p.join(tmpDir.path, 'Scanned_Lecture.pdf'),
                extractionStatus: const Value('needs_ocr'),
                createdAt: DateTime.now().millisecondsSinceEpoch,
                updatedAt: DateTime.now().millisecondsSinceEpoch,
              ),
            );
        return (prefs, db, tmpDir, docRepo);
      });

      final (prefs, db, tmpDir, docRepo) = setup!;
      addTearDown(() async {
        await tester.runAsync(() async {
          await db.close();
          if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
        });
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            appDatabaseProvider.overrideWithValue(db),
            documentKnowledgeRepositoryProvider.overrideWithValue(docRepo),
          ],
          child: _wrapApp(
            locale: const Locale('ar'),
            child: const AiGeneratorTab(),
          ),
        ),
      );
      await _pumpUntilFound(tester, find.text('Scanned_Lecture.pdf'));

      expect(find.text('.PDF • يحتاج OCR'), findsOneWidget);

      await tester.ensureVisible(find.byIcon(Icons.delete_outline).first);
      await tester.tap(find.byIcon(Icons.delete_outline).first);
      await tester.pumpAndSettle();

      expect(find.text('حذف المستند؟'), findsOneWidget);
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();
      expect(find.text('Scanned_Lecture.pdf'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.delete_outline).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('حذف'));
      await _pumpUi(tester);
      await _pumpUi(tester);

      final remaining = await tester.runAsync(() => docRepo.listActiveDocuments());
      expect(remaining, isEmpty);
    },
  );

  testWidgets(
    'AiChatTab double-tap creates only one conversation',
    timeout: const Timeout(Duration(seconds: 30)),
    (tester) async {
      final setup = await tester.runAsync(() async {
        SharedPreferences.setMockInitialValues(const <String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final db = AppDatabase(NativeDatabase.memory());
        return (prefs, db);
      });

      final (prefs, db) = setup!;
      addTearDown(() async {
        await tester.runAsync(() async {
          await db.close();
        });
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            appDatabaseProvider.overrideWithValue(db),
          ],
          child: _wrapApp(
            locale: const Locale('en'),
            child: const AiChatTab(),
          ),
        ),
      );
      await _pumpUntilFound(tester, find.text('New'));

      await tester.tap(find.text('New'));
      await tester.tap(find.text('New'), warnIfMissed: false);
      await _pumpUi(tester);
      await _pumpUi(tester);

      final conversations =
          await tester.runAsync(() => db.select(db.chatConversations).get());
      expect(conversations!.length, equals(1));
    },
  );

  testWidgets(
    'QuizRunnerScreen flushes unsaved Fill-Blank text before popping back',
    timeout: const Timeout(Duration(seconds: 30)),
    (tester) async {
      final setup = await tester.runAsync(() async {
        SharedPreferences.setMockInitialValues(const <String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final db = AppDatabase(NativeDatabase.memory());
        final repo = InteractiveQuizRepository(db);
        final quizId = await repo.createQuiz(
          title: 'Flush Test Quiz',
          questions: const <QuizQuestionItem>[
            QuizQuestionItem(
              id: 'q-temp-1',
              quizId: '',
              orderIndex: 0,
              questionType: QuizQuestionType.fillBlank,
              prompt: 'The protocol ____ provides reliable transport.',
              payload: <String, Object?>{},
              correctAnswer: 'TCP',
              explanation: 'TCP provides reliable ordered delivery.',
            ),
          ],
        );
        final quiz = (await repo.getQuizById(quizId))!;
        final attempt = await repo.startAttempt(
          quizId,
          initialStatus: QuizAttemptStatus.inProgress,
        );
        return (prefs, db, repo, quiz, attempt);
      });

      final (prefs, db, repo, quiz, attempt) = setup!;
      addTearDown(() async {
        await tester.runAsync(() async {
          await db.close();
        });
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            appDatabaseProvider.overrideWithValue(db),
            interactiveQuizRepositoryProvider.overrideWithValue(repo),
          ],
          child: _wrapApp(
            locale: const Locale('en'),
            child: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => QuizRunnerScreen(
                            quiz: quiz,
                            resumeAttemptId: attempt.id,
                          ),
                        ),
                      );
                    },
                    child: const Text('Launch Quiz'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Launch Quiz'));
      await _pumpUntilFound(tester, find.byType(TextField));

      await tester.enterText(find.byType(TextField).first, 'TCP');
      await tester.pump();

      // Immediately press AppBar back button before the 450ms debounce fires.
      await tester.tap(find.byTooltip('Back'));
      await _pumpUi(tester);
      await _pumpUi(tester);

      final savedAnswers = await tester.runAsync(
        () => (db.select(db.quizAttemptAnswers)
              ..where((a) => a.attemptId.equals(attempt.id)))
            .get(),
      );
      expect(savedAnswers, hasLength(1));
      expect(savedAnswers!.single.userAnswerJson, contains('TCP'));
    },
  );

  testWidgets(
    'DocumentImportActions.recoverPendingPdfOcrForDocuments recovers needs_ocr PDF pages automatically when rasterizer is available',
    timeout: const Timeout(Duration(seconds: 30)),
    (tester) async {
      final setup = await tester.runAsync(() async {
        SharedPreferences.setMockInitialValues(const <String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final db = AppDatabase(NativeDatabase.memory());
        final tmpDir = await Directory.systemTemp.createTemp('auto_ocr_');
        final pdfFile = File(p.join(tmpDir.path, 'ITG_LEC05.pdf'))
          ..writeAsBytesSync(<int>[0x25, 0x50, 0x44, 0x46]);

        await db.into(db.documents).insert(
              DocumentsCompanion.insert(
                id: 'doc-itg-lec05',
                title: 'ITG LEC05.PDF',
                originalName: 'ITG_LEC05.pdf',
                fileExt: '.pdf',
                mimeType: 'application/pdf',
                checksumSha256: 'sha-itg-05',
                sizeBytes: 4,
                localPath: pdfFile.path,
                extractionStatus: const Value('needs_ocr'),
                totalUnits: const Value(2),
                extractedUnits: const Value(0),
                createdAt: DateTime.now().millisecondsSinceEpoch,
                updatedAt: DateTime.now().millisecondsSinceEpoch,
              ),
            );
        for (final page in [1, 2]) {
          await db.into(db.documentUnitReports).insert(
                DocumentUnitReportsCompanion.insert(
                  id: 'rep-$page',
                  documentId: 'doc-itg-lec05',
                  unitIndex: page,
                  unitType: 'pdf_page',
                  sourceLocatorJson: '{"page":$page}',
                  status: 'needs_ocr',
                  warningCode: const Value('WARN_SCANNED_PAGE_NEEDS_OCR'),
                  createdAt: DateTime.now().millisecondsSinceEpoch,
                ),
              );
        }
        return (prefs, db, tmpDir);
      });

      final (prefs, db, tmpDir) = setup!;
      addTearDown(() async {
        await tester.runAsync(() async {
          await db.close();
          if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
        });
      });

      final fakeRasterizer = PdfPageRasterizer(
        bridge: _FakePdfRasterizerBridge(),
      );
      final fakeOcr = HybridOcrService(
        localEngine: _FakeArabicEnglishOcrEngine(),
      );

      var recovered = false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            appDatabaseProvider.overrideWithValue(db),
            pdfPageRasterizerProvider.overrideWithValue(fakeRasterizer),
            hybridOcrServiceProvider.overrideWithValue(fakeOcr),
          ],
          child: _wrapApp(
            locale: const Locale('ar'),
            child: Consumer(
              builder: (context, ref, _) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () async {
                      recovered = await DocumentImportActions
                          .recoverPendingPdfOcrForDocuments(
                        context: context,
                        ref: ref,
                        documentIds: const <String>['doc-itg-lec05'],
                      );
                    },
                    child: const Text('Recover'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Recover'));
      await _pumpUntilFound(tester, find.text('أوافق على المعالجة'));
      await tester.tap(find.text('أوافق على المعالجة'));
      for (var i = 0; i < 20 && !recovered; i++) {
        await _pumpUi(tester);
      }

      expect(recovered, isTrue);
      final chunks = await tester.runAsync(
        () => (db.select(db.documentChunks)
              ..where((c) => c.documentId.equals('doc-itg-lec05')))
            .get(),
      );
      expect(chunks, hasLength(2));
      expect(chunks!.first.rawText, contains('حوكمة تقنية المعلومات'));

      final updatedDoc = await tester.runAsync(
        () => (db.select(db.documents)
              ..where((d) => d.id.equals('doc-itg-lec05')))
            .getSingle(),
      );
      expect(updatedDoc!.extractionStatus, equals('extracted'));
    },
  );
}

class _FakePdfRasterizerBridge implements PdfPageRasterizerBridge {
  @override
  bool get isSupportedOnCurrentPlatform => true;

  @override
  Future<PdfRasterizedPage> renderPage({
    required String pdfPath,
    required int pageNumber,
    required String outputPath,
    int dpi = 200,
  }) async {
    File(outputPath).writeAsBytesSync(<int>[0x89, 0x50, 0x4E, 0x47]);
    return PdfRasterizedPage(
      pageNumber: pageNumber,
      imagePath: outputPath,
      width: 800,
      height: 1100,
    );
  }
}

class _FakeArabicEnglishOcrEngine implements LocalOcrEngine {
  @override
  String get engineId => 'fake_test_ocr';

  @override
  bool get supportsArabic => true;

  @override
  bool get supportsEnglish => true;

  @override
  Future<OcrEngineOutput> recognize(OcrPageInput page) async {
    return OcrEngineOutput(
      text:
          'الفصل الخامس: حوكمة تقنية المعلومات IT Governance الصفحة ${page.pageNumber}',
      confidence: 0.94,
      engineId: engineId,
    );
  }
}
