import 'dart:io';

import 'package:drift/native.dart';
import 'package:flashcard_quiz_app/app/providers.dart';
import 'package:flashcard_quiz_app/core/database/app_database.dart';
import 'package:flashcard_quiz_app/features/ai_chat/presentation/ai_chat_conversation_screen.dart';
import 'package:flashcard_quiz_app/features/extraction/data/unified_extraction_pipeline.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_knowledge_repository.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_storage_service.dart';
import 'package:flashcard_quiz_app/features/professor/domain/professor_models.dart';
import 'package:flashcard_quiz_app/features/search/data/adaptive_lexical_search_engine.dart';
import 'package:flashcard_quiz_app/features/study_assistant/presentation/ai_study_assistant_tab.dart';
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

void main() {
  testWidgets(
    'Professor Mode UI renders smoothly in AI Study Assistant & AI Chat across Arabic RTL, English LTR, Dark Mode & narrow 360x780 screens without overflow',
    timeout: const Timeout(Duration(seconds: 30)),
    (tester) async {
      final setup = await tester.runAsync(() async {
        SharedPreferences.setMockInitialValues(const <String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final db = AppDatabase(NativeDatabase.memory());
        final tmpDir = await Directory.systemTemp.createTemp('prof_ui_');
        final docRepo = DocumentKnowledgeRepository(
          db,
          DocumentStorageService(rootDirProvider: () async => tmpDir),
          const UnifiedExtractionPipeline(),
          searchEngine: AdaptiveLexicalSearchEngine(db),
        );
        final docFile = File(p.join(tmpDir.path, 'algorithms.md'))
          ..writeAsStringSync(
            '# Divide and Conquer\n\n'
            'Merge Sort divides an array recursively in O(n log n) time complexity.\n',
          );
        final docRes = await docRepo.importAndExtractDocument(sourcePath: docFile.path);
        return (prefs, db, tmpDir, docRes.documentId);
      });

      final (prefs, db, tmpDir, docId) = setup!;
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

      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // 1. Arabic RTL Study Assistant with Professor Mode toggle + 4 Levels + 9 Styles + Scoped Inspector
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('ar'),
            supportedLocales: [Locale('ar'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: AiStudyAssistantTab(),
            ),
          ),
        ),
      );
      await _pumpUntilFound(tester, find.byKey(const ValueKey('professor_mode_switch')));

      expect(find.text('وضع الأستاذ الأكاديمي'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('professor_mode_switch')));
      await _pumpUi(tester);

      // All 4 levels appear
      for (final lvl in ProfessorTeachingLevel.values) {
        expect(find.text(lvl.labelAr), findsOneWidget);
      }

      // Open explanation style picker bottom sheet & choose "خطوة بخطوة"
      await tester.tap(find.byKey(const ValueKey('professor_style_picker')));
      await _pumpUntilFound(tester, find.text('خطوة بخطوة'));
      await tester.tap(find.text('خطوة بخطوة'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.textContaining('خطوة بخطوة'), findsWidgets);

      // Open Scoped Sources & Learning Memory inspector
      await tester.tap(find.byKey(const ValueKey('professor_context_inspector')));
      await _pumpUntilFound(tester, find.text('تخصص الجلسة والذاكرة التعليمية'));
      expect(find.text('تخصص الجلسة والذاكرة التعليمية'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // 2. English LTR Dark Mode AI Chat Conversation Screen with scoped Doc + Quick Action buttons
      final chatRepo = container.read(aiChatRepositoryProvider);
      final convId = await tester.runAsync(() async {
        return chatRepo.createConversation(
          title: 'Algorithms Seminar',
          selectedDocumentIds: <String>[docId],
          professorConfig: const ProfessorSessionConfig(
            enabled: true,
            teachingLevel: ProfessorTeachingLevel.academic,
            explanationStyle: ProfessorExplanationStyle.detailed,
          ),
        );
      });
      final conv = (await tester.runAsync(() => chatRepo.getConversation(convId!)))!;

      // Seed offline grounded response directly via ProfessorModeService to render Quick Action Bar
      final profRes = await tester.runAsync(
        () => container.read(professorModeServiceProvider).askProfessor(
              query: 'Explain Merge Sort step by step',
              documentIds: <String>{docId},
              config: conv.professorConfig,
              memory: conv.learningMemory,
              offlineOnly: true,
            ),
      );
      await tester.runAsync(
        () => chatRepo.saveStudyTurn(
          conversationId: convId!,
          userText: 'Explain Merge Sort step by step',
          response: profRes!.response,
          updatedMemory: profRes.updatedMemory,
        ),
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            locale: const Locale('en'),
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: Directionality(
              textDirection: TextDirection.ltr,
              child: AiChatConversationScreen(conversation: conv),
            ),
          ),
        ),
      );
      await _pumpUntilFound(tester, find.text('Professor Mode'));
      await _pumpUntilFound(tester, find.byType(ListView));
      await _pumpUi(tester);

      expect(find.text('Professor Mode'), findsOneWidget);
      // Scroll inside chat message list so citations & quick action bar enter viewport cleanly
      for (var s = 0; s < 5 && find.text('Verified Sources:').evaluate().isEmpty; s++) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -280));
        await _pumpUi(tester);
      }
      expect(find.text('Verified Sources:'), findsOneWidget);
      // All 5 follow-up action buttons visible in Professor Mode
      for (final action in ProfessorQuickAction.values) {
        expect(find.text(action.labelEn), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    },
  );
}
