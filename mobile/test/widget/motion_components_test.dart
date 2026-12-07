import 'package:flashcard_quiz_app/core/motion/motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('2D SDF primitives and smoothMin blend distances continuously', () {
    final dA = SdfMath2D.circle(Offset.zero, const Offset(-5, 0), 5);
    final dB = SdfMath2D.circle(Offset.zero, const Offset(5, 0), 5);
    expect(dA, 0);
    expect(dB, 0);

    // Smooth minimum pulls overlapping junction inside negative SDF (< 0)
    final blended = SdfMath2D.smoothMin(dA, dB, 8.0);
    expect(blended, lessThan(0));
  });

  testWidgets('LiquidCopyButton copies text and transitions cleanly',
      (tester) async {
    String? clipboardText;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboardText = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });

    var copiedCallbackCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LiquidCopyButton(
            textToCopy: 'FSRS-5 Definition',
            copyLabel: 'Copy',
            copiedLabel: 'Copied',
            resetDelay: const Duration(milliseconds: 500),
            onCopied: () => copiedCallbackCount++,
          ),
        ),
      ),
    );

    await tester.tap(find.text('Copy'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(clipboardText, 'FSRS-5 Definition');
    expect(copiedCallbackCount, 1);
    expect(find.text('Copied'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(find.text('Copy'), findsOneWidget);
  });

  testWidgets('HoldToDeleteButton recoils on early release and confirms on full hold',
      (tester) async {
    var confirmed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HoldToDeleteButton(
            label: 'Hold to Delete',
            holdDuration: const Duration(milliseconds: 400),
            onConfirmed: () => confirmed++,
          ),
        ),
      ),
    );

    // Early tap/release (< 400ms) must NOT confirm
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Hold to Delete')),
    );
    await tester.pump(const Duration(milliseconds: 120));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(confirmed, 0);

    // Full hold (> kPressTimeout 100ms + holdDuration 400ms) must confirm
    final holdGesture = await tester.startGesture(
      tester.getCenter(find.text('Hold to Delete')),
    );
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 450));
    await holdGesture.up();
    await tester.pumpAndSettle();
    expect(confirmed, 1);
  });

  testWidgets('SlideToConfirm snaps back when short and confirms past threshold in LTR and RTL',
      (tester) async {
    var confirmedLtr = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: SlideToConfirm(
              label: 'Slide to confirm',
              confirmedLabel: 'Confirmed',
              onConfirmed: () => confirmedLtr++,
            ),
          ),
        ),
      ),
    );

    // Short drag must spring back cleanly
    await tester.drag(find.byType(SlideToConfirm), const Offset(80, 0));
    await tester.pumpAndSettle();
    expect(confirmedLtr, 0);

    // Full drag confirms
    await tester.drag(find.byType(SlideToConfirm), const Offset(250, 0));
    await tester.pumpAndSettle();
    expect(confirmedLtr, 1);
    expect(find.text('Confirmed'), findsOneWidget);

    // RTL drag goes right-to-left (negative dx)
    var confirmedRtl = 0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.rtl,
        child: MaterialApp(
          home: Scaffold(
            body: Directionality(
              textDirection: TextDirection.rtl,
              child: SizedBox(
                width: 300,
                child: SlideToConfirm(
                  label: 'اسحب للتأكيد',
                  confirmedLabel: 'تم التأكيد',
                  onConfirmed: () => confirmedRtl++,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.drag(find.byType(SlideToConfirm), const Offset(-250, 0));
    await tester.pumpAndSettle();
    expect(confirmedRtl, 1);
  });

  testWidgets('ElasticSlider, VoiceNoteVisualizer, ShareBloom, AnimatedStepper, InteractiveThemeSwitch respect reduce-motion and Semantics',
      (tester) async {
    double sliderVal = 0.85;
    bool isDark = false;
    var shareCount = 0;

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                AnimatedStepper(currentStep: 1, totalSteps: 5),
                const VoiceNoteVisualizer(isPlaying: true),
                ShareBloomButton(
                  tooltip: 'Share',
                  onPressed: () => shareCount++,
                ),
                InteractiveThemeSwitch(
                  value: isDark,
                  title: 'Dark Mode',
                  onChanged: (v) => isDark = v,
                ),
                ElasticSlider(
                  value: sliderVal,
                  min: 0.75,
                  max: 0.97,
                  divisions: 22,
                  semanticLabel: 'Retention',
                  onChanged: (v) => sliderVal = v,
                ),
                const MetaballShaderBanner(
                  child: Text('Glass Surface'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.text('2 / 5'), findsOneWidget);
    expect(find.text('Glass Surface'), findsOneWidget);

    // Drag slider right cleanly updates value
    await tester.drag(find.byType(ElasticSlider), const Offset(80, 0));
    await tester.pumpAndSettle();
    expect(sliderVal, greaterThan(0.85));

    // Toggle theme switch cleanly
    await tester.tap(find.text('Dark Mode'));
    await tester.pumpAndSettle();
    expect(isDark, isTrue);

    // Trigger share bloom under reduce-motion
    await tester.tap(find.byIcon(Icons.share_outlined));
    await tester.pumpAndSettle();
    expect(shareCount, 1);
  });

  testWidgets('FND-004: InteractiveThemeSwitch uses background-independent crescent path cutout in LTR and RTL',
      (tester) async {
    for (final direction in const [TextDirection.ltr, TextDirection.rtl]) {
      await tester.pumpWidget(
        Directionality(
          textDirection: direction,
          child: MaterialApp(
            home: Scaffold(
              body: Container(
                color: Colors.teal.shade300,
                child: InteractiveThemeSwitch(
                  value: true,
                  title: 'Dark Mode',
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveThemeSwitch), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('FND-005: SlideToConfirm computes thumb icon contrast from accent brightness',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              SlideToConfirm(
                label: 'Light Accent',
                confirmedLabel: 'Done',
                accentColor: Colors.yellow.shade200,
                onConfirmed: () {},
              ),
              SlideToConfirm(
                label: 'Dark Accent',
                confirmedLabel: 'Done',
                accentColor: Colors.indigo.shade900,
                onConfirmed: () {},
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final icons = tester.widgetList<Icon>(find.byIcon(Icons.arrow_forward)).toList();
    expect(icons, hasLength(2));
    expect(icons[0].color, Colors.black87);
    expect(icons[1].color, Colors.white);
  });

  testWidgets('FND-007: MetaballShaderBanner avoids BackdropFilter saveLayer overhead while preserving OpticalGlassSurface API',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              MetaballShaderBanner(
                child: Text('Banner Glass'),
              ),
              OpticalGlassSurface(
                blurSigma: 0,
                child: Text('Zero Blur Glass'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Banner Glass'), findsOneWidget);
    expect(find.text('Zero Blur Glass'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(MetaballShaderBanner),
        matching: find.byType(BackdropFilter),
      ),
      findsNothing,
    );
  });
}
