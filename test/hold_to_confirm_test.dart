import 'package:evacuation_app/presentation/theme/app_theme.dart';
import 'package:evacuation_app/presentation/widgets/hold_to_confirm.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

/// The press-and-hold that starts a help request: nothing happens until the
/// finger has stayed down for two seconds, the progress is visible meanwhile,
/// and letting go early cancels.
void main() {
  int fired = 0;
  int opened = 0;

  Future<void> pumpButton(WidgetTester tester,
      {bool reduceMotion = false}) async {
    fired = 0;
    opened = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
          child: child!,
        ),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: HoldToConfirmButton(
                icon: Icons.sos_rounded,
                label: 'Request help',
                hint: 'Press and hold for 2 seconds',
                onCompleted: () => fired++,
                onOpenForm: () => opened++,
              ),
            ),
          ),
        ),
      ),
    );
  }

  double progress(WidgetTester tester) =>
      tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value!;

  testWidgets('a tap does nothing', (tester) async {
    await pumpButton(tester);
    await tester.tap(find.text('Request help'));
    await tester.pump(const Duration(seconds: 3));
    expect(fired, 0);
    expect(progress(tester), 0);
  });

  testWidgets('holding fills the bar, and fires once after two seconds',
      (tester) async {
    await pumpButton(tester);
    expect(progress(tester), 0);
    expect(find.text('Press and hold for 2 seconds'), findsOneWidget);

    final gesture =
        await tester.startGesture(tester.getCenter(find.text('Request help')));
    await tester.pump(const Duration(milliseconds: 100)); // the press registers
    await tester.pump(const Duration(seconds: 1));
    expect(fired, 0);
    expect(progress(tester), inInclusiveRange(0.4, 0.6),
        reason: 'about half way after one second');
    expect(find.text('Keep holding…'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 800));
    expect(fired, 0, reason: 'not yet: under two seconds');
    expect(progress(tester), greaterThan(0.8));

    await tester.pump(const Duration(milliseconds: 300));
    expect(fired, 1);
    expect(progress(tester), 0, reason: 'ready again');

    // Keeping the finger down fires nothing more, and neither does lifting it.
    await tester.pump(const Duration(seconds: 5));
    await gesture.up();
    await tester.pump(const Duration(seconds: 1));
    expect(fired, 1);
  });

  testWidgets('letting go early empties the bar and does nothing',
      (tester) async {
    await pumpButton(tester);
    final gesture =
        await tester.startGesture(tester.getCenter(find.text('Request help')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 1500));
    expect(progress(tester), greaterThan(0.6));

    await gesture.up();
    await tester.pump();
    expect(progress(tester), 0);
    expect(find.text('Request help'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    expect(fired, 0);
  });

  testWidgets('dragging away cancels it, as a scroll would', (tester) async {
    await pumpButton(tester);
    final gesture =
        await tester.startGesture(tester.getCenter(find.text('Request help')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 800));
    await gesture.moveBy(const Offset(0, 400));
    await tester.pump();
    await gesture.up();
    await tester.pump(const Duration(seconds: 5));
    expect(fired, 0);
    expect(progress(tester), 0);
  });

  testWidgets('each hold needs the full two seconds again', (tester) async {
    await pumpButton(tester);
    var gesture =
        await tester.startGesture(tester.getCenter(find.text('Request help')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 1500));
    await gesture.up();
    await tester.pump();

    gesture =
        await tester.startGesture(tester.getCenter(find.text('Request help')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 1500));
    expect(fired, 0, reason: 'the first 1.5 s did not carry over');
    await tester.pump(const Duration(milliseconds: 600));
    expect(fired, 1);
    await gesture.up();
  });

  testWidgets('"reduce motion" does not shorten the hold', (tester) async {
    await pumpButton(tester, reduceMotion: true);
    final gesture =
        await tester.startGesture(tester.getCenter(find.text('Request help')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));
    expect(fired, 0);
    await tester.pump(const Duration(milliseconds: 1200));
    expect(fired, 1);
    await gesture.up();
  });

  testWidgets('people who cannot hold get the form from the actions menu',
      (tester) async {
    final handle = tester.ensureSemantics();
    await pumpButton(tester);
    final data = tester
        .getSemantics(find.bySemanticsLabel(RegExp('Request help')))
        .getSemanticsData();
    expect(data.hasAction(SemanticsAction.customAction), isTrue);
    expect(data.label, contains('Press and hold for 2 seconds'));
    expect(opened, 0);
    expect(fired, 0);
    handle.dispose();
  });

  testWidgets('the hold is two seconds', (tester) async {
    expect(kHoldToSend, const Duration(seconds: 2));
  });
}
