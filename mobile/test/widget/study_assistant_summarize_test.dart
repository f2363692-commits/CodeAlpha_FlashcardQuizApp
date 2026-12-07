import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flashcard_quiz_app/app/providers.dart';
import 'package:flashcard_quiz_app/core/database/app_database.dart';
import 'package:flashcard_quiz_app/features/study_assistant/presentation/ai_study_assistant_tab.dart';

void main() {
  testWidgets(
    'ISS-01: AiStudyAssistantTab renders and selects Summarize Section in Arabic RTL',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting();
      addTearDown(() async => db.close());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            appDatabaseProvider.overrideWithValue(db),
          ],
          child: const MaterialApp(
            locale: Locale('ar'),
            supportedLocales: [Locale('en'), Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: AiStudyAssistantTab(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final chip = find.widgetWithText(ChoiceChip, 'تلخيص قسم');
      expect(chip, findsOneWidget);
      await tester.tap(chip);
      await tester.pumpAndSettle();

      final widget = tester.widget<ChoiceChip>(chip);
      expect(widget.selected, isTrue);
    },
  );

  testWidgets(
    'ISS-01: AiStudyAssistantTab renders and selects Summarize Section in English LTR',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting();
      addTearDown(() async => db.close());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            appDatabaseProvider.overrideWithValue(db),
          ],
          child: const MaterialApp(
            locale: Locale('en'),
            home: Directionality(
              textDirection: TextDirection.ltr,
              child: AiStudyAssistantTab(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final chip = find.widgetWithText(ChoiceChip, 'Summarize Section');
      expect(chip, findsOneWidget);
      await tester.tap(chip);
      await tester.pumpAndSettle();

      final widget = tester.widget<ChoiceChip>(chip);
      expect(widget.selected, isTrue);
    },
  );
}
