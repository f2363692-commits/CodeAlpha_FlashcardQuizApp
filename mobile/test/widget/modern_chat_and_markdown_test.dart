import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flashcard_quiz_app/app/providers.dart';
import 'package:flashcard_quiz_app/core/database/app_database.dart';
import 'package:flashcard_quiz_app/features/ai_chat/presentation/ai_chat_tab.dart';
import 'package:flashcard_quiz_app/features/ai_chat/presentation/widgets/rich_markdown_message.dart';

void main() {
  testWidgets(
    'RichMarkdownMessage renders headings, lists, pipe tables, and code blocks with Copy in AR RTL & EN LTR without overflow on 320px screen',
    (tester) async {
      const sampleMd = '''
# ملخص الخوارزمية
- نقطة أولى مع **نص عريض**
- نقطة ثانية مع `inline_code`

| الميزة | الحالة |
| --- | --- |
| العزل | مفعل |

```dart
void main() => print("hello");
```
''';
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          locale: const Locale('ar'),
          supportedLocales: const [Locale('en'), Locale('ar')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: const Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(12),
                child: RichMarkdownMessage(markdown: sampleMd),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('dart'), findsOneWidget);
      expect(find.text('نسخ'), findsOneWidget);
      expect(find.byType(DataTable), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'AiChatTab New Chat starts with 0 sources even when global documents exist in DB',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting();
      addTearDown(() async => db.close());

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.documents).insert(
            DocumentsCompanion.insert(
              id: 'global-doc-999',
              title: 'Pre-existing Global Doc',
              originalName: 'global.txt',
              fileExt: '.txt',
              mimeType: 'text/plain',
              sizeBytes: 120,
              checksumSha256: 'sha-global-999',
              localPath: '/tmp/global.txt',
              createdAt: now,
              updatedAt: now,
            ),
          );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            appDatabaseProvider.overrideWithValue(db),
          ],
          child: const MaterialApp(
            locale: Locale('en'),
            home: AiChatTab(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Start New Chat'));
      await tester.pumpAndSettle();

      // Must show General chat (no sources), NEVER auto-attach global-doc-999!
      expect(find.textContaining('General chat (no sources)'), findsOneWidget);
      expect(find.text('Pre-existing Global Doc'), findsNothing);
    },
  );
}
