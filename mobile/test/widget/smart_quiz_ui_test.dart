import 'dart:io';

import 'package:drift/native.dart';
import 'package:flashcard_quiz_app/app/providers.dart';
import 'package:flashcard_quiz_app/core/database/app_database.dart';
import 'package:flashcard_quiz_app/features/extraction/data/unified_extraction_pipeline.dart';
import 'package:flashcard_quiz_app/features/interactive_quiz/domain/quiz_models.dart';
import 'package:flashcard_quiz_app/features/interactive_quiz/presentation/interactive_quiz_tab.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_knowledge_repository.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_storage_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpUi(WidgetTester tester) async {
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 60));
  });
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 120));
}

Future<void> _pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  int maxAttempts = 30,
}) async {
  for (var i = 0; i < maxAttempts; i++) {
    if (finder.evaluate().isNotEmpty) return;
    await _pumpUi(tester);
  }
}

Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 12; i++) {
    if (finder.evaluate().isNotEmpty) {
      await tester.ensureVisible(finder.first);
      await _pumpUi(tester);
      return;
    }
    final lists = find.byType(ListView);
    if (lists.evaluate().isNotEmpty) {
      await tester.drag(
        lists.last,
        const Offset(0, -280),
        warnIfMissed: false,
      );
    }
    await _pumpUi(tester);
  }
}

void main() {
  testWidgets(
    'Smart Quiz UI renders 6 interactive type cards in RTL & LTR, enforces Single/Multi/Comprehensive setup, saves answers immediately, and shows History/Review/Analytics',
    timeout: const Timeout(Duration(seconds: 30)),
    (tester) async {
      final setup = await tester.runAsync(() async {
        SharedPreferences.setMockInitialValues(const <String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final db = AppDatabase(NativeDatabase.memory());
        final tmpDir = await Directory.systemTemp.createTemp('smart_quiz_ui_');
        final docRepo = DocumentKnowledgeRepository(
          db,
          DocumentStorageService(rootDirProvider: () async => tmpDir),
          const UnifiedExtractionPipeline(),
        );
        final docFile = File(p.join(tmpDir.path, 'networks.md'))
          ..writeAsStringSync(
            'TCP ensures reliable ordered packet delivery across networks.\n\n'
            'UDP delivers fast connectionless datagrams with lower overhead.\n\n'
            'DNS translates human domain names into numeric IP addresses.\n\n'
            'TLS encrypts transport traffic using asymmetric handshake and session keys.\n',
          );
        await docRepo.importAndExtractDocument(sourcePath: docFile.path);
        return (prefs, db, tmpDir);
      });

      final (prefs, db, tmpDir) = setup!;
      addTearDown(() async {
        await tester.runAsync(() async {
          await db.close();
          if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
        });
      });

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          appDatabaseProvider.overrideWithValue(db),
        ],
      );
      addTearDown(container.dispose);

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // 1. Arabic RTL rendering & interactive 6-type selection
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('ar'),
            supportedLocales: [Locale('ar'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: InteractiveQuizTab(),
          ),
        ),
      );
      await _pumpUi(tester);

      // Verify all 6 question type cards exist in Arabic UI
      for (final type in QuizQuestionType.values) {
        expect(find.text(type.labelAr), findsWidgets);
      }

      // Verify Comprehensive default shows all 6 selected types
      expect(find.textContaining('الأنواع المختارة (6)'), findsOneWidget);

      // Verify Multi Type mode allows picking multiple types cleanly
      await tester.tap(
        find.widgetWithText(ChoiceChip, QuizTypeSelectionMode.multiType.labelAr),
      );
      await _pumpUi(tester);
      await tester.tap(find.text(QuizQuestionType.mcq.labelAr).first);
      await _pumpUi(tester);
      expect(find.textContaining('الأنواع المختارة ('), findsOneWidget);

      // Switch to Single Type mode & pick True/False only
      await tester.tap(
        find.widgetWithText(ChoiceChip, QuizTypeSelectionMode.singleType.labelAr),
      );
      await _pumpUi(tester);
      await tester.tap(find.text(QuizQuestionType.trueFalse.labelAr).first);
      await _pumpUi(tester);

      expect(find.textContaining('الأنواع المختارة (1)'), findsOneWidget);

      // Scroll down to Create Quiz button & tap it
      await _scrollTo(tester, find.text('إنشاء الاختبار'));
      await tester.tap(find.text('إنشاء الاختبار'));
      await _pumpUntilFound(tester, find.textContaining('التقدم:'));

      // Now inside QuizRunnerScreen: answer Question 1, verify Auto-saved progress
      expect(find.textContaining('التقدم:'), findsOneWidget);
      await tester.tap(find.byType(RadioListTile<String>).first);
      await _pumpUntilFound(tester, find.textContaining('التقدم: 1 /'));
      expect(find.textContaining('التقدم: 1 /'), findsOneWidget);

      // Submit & confirm dialog
      await _scrollTo(tester, find.text('إنهاء الاختبار وعرض النتيجة'));
      await tester.tap(find.text('إنهاء الاختبار وعرض النتيجة'));
      await _pumpUntilFound(tester, find.text('إنهاء وتصحيح'));
      await _pumpUi(tester);
      await tester.tap(find.text('إنهاء وتصحيح'));
      await _pumpUntilFound(tester, find.text('مراجعة الإجابات'));

      // Open Quiz Review screen & verify exact review labels
      await tester.tap(find.text('مراجعة الإجابات'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await _pumpUntilFound(tester, find.textContaining('السؤال:'));
      expect(find.textContaining('السؤال:'), findsWidgets);
      expect(find.textContaining('إجابة المستخدم:'), findsWidgets);
      expect(find.textContaining('الإجابة الصحيحة:'), findsWidgets);
      expect(find.textContaining('التفسير:'), findsWidgets);

      // Navigate back to InteractiveQuizTab -> verify History & Analytics tabs
      await tester.tap(find.byType(BackButton).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await _pumpUntilFound(tester, find.text('مراجعة الإجابات'));
      await tester.tap(find.byType(BackButton).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await _pumpUntilFound(tester, find.text('السجل والمراجعة'));

      await tester.tap(find.text('السجل والمراجعة'));
      await _pumpUntilFound(tester, find.text('مكتمل'));
      expect(find.text('مكتمل'), findsWidgets);

      await tester.tap(find.text('الأداء'));
      await _pumpUntilFound(tester, find.text('متوسط الدرجات'));
      expect(find.text('متوسط الدرجات'), findsOneWidget);
      expect(find.text('الأداء حسب نوع السؤال'), findsOneWidget);

      // 2. English LTR rendering check
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('en'),
            supportedLocales: [Locale('ar'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: InteractiveQuizTab(),
          ),
        ),
      );
      await _pumpUi(tester);
      expect(find.text('Interactive Quiz'), findsOneWidget);
      await tester.tap(find.text('Quiz Setup'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await _pumpUntilFound(tester, find.text('Multiple Choice'));
      for (final type in QuizQuestionType.values) {
        expect(find.text(type.labelEn), findsWidgets);
      }
    },
  );
}
