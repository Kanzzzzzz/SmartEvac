import 'package:evacuation_app/data/models/evacuation_center.dart';
import 'package:evacuation_app/presentation/theme/app_theme.dart';
import 'package:evacuation_app/presentation/theme/status_colors.dart';
import 'package:evacuation_app/presentation/theme/tokens.dart';
import 'package:evacuation_app/presentation/widgets/app_card.dart';
import 'package:evacuation_app/presentation/widgets/capacity_meter.dart';
import 'package:evacuation_app/presentation/widgets/confirm_dialog.dart';
import 'package:evacuation_app/presentation/widgets/pressable.dart';
import 'package:evacuation_app/presentation/widgets/progress_ring.dart';
import 'package:evacuation_app/presentation/widgets/section_header.dart';
import 'package:evacuation_app/presentation/widgets/state_views.dart';
import 'package:evacuation_app/presentation/widgets/status_chip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget host(
  Widget child, {
  double textScale = 1.0,
  Brightness brightness = Brightness.light,
  Size size = const Size(360, 720),
}) {
  return MaterialApp(
    theme: brightness == Brightness.light ? AppTheme.light() : AppTheme.dark(),
    home: MediaQuery(
      data: MediaQueryData(
        size: size,
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
}

EvacuationCenter center({
  int occupancy = 0,
  int capacity = 100,
  String status = CenterStatus.open,
}) =>
    EvacuationCenter(
      nodeId: 1,
      centerName: 'Test Gym',
      maxCapacity: capacity,
      currentOccupancy: occupancy,
      currentStatus: status,
    );

void main() {
  group('center tone', () {
    test('Open with room is open', () {
      expect(toneForCenter(center()), StatusTone.open);
      expect(labelForCenter(center()), 'Open');
    });
    test('Open at capacity reads as Full', () {
      final c = center(occupancy: 100);
      expect(toneForCenter(c), StatusTone.full);
      expect(labelForCenter(c), 'Full');
    });
    test('Full and Closed keep their own meaning', () {
      expect(toneForCenter(center(status: CenterStatus.full)), StatusTone.full);
      expect(labelForCenter(center(status: CenterStatus.closed)), 'Closed');
    });
  });

  for (final brightness in Brightness.values) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
          'shared widgets lay out without overflow '
          '(${brightness.name}, text x$scale)', (tester) async {
        await tester.pumpWidget(host(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionHeader(
                title: 'Nearest evacuation centers',
                subtitle: 'Sorted by distance from you',
                actionLabel: 'See all',
                onAction: _noop,
              ),
              AppCard(
                onTap: _noop,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(spacing: 8, runSpacing: 8, children: const [
                      StatusChip(tone: StatusTone.open, label: 'Open'),
                      StatusChip(tone: StatusTone.blocked, label: 'Road closed'),
                    ]),
                    const CapacityMeter(current: 180, max: 240),
                  ],
                ),
              ),
              const EmptyState(
                icon: Icons.inbox_rounded,
                title: 'No centers yet',
                message: 'Centers appear here once the MDRRMO adds them.',
                actionLabel: 'Refresh',
                onAction: _noop,
              ),
              const ProgressRing(value: 0.6),
            ],
          ),
          textScale: scale,
          brightness: brightness,
        ));
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('Pressable guarantees a 48dp target and fires onTap',
      (tester) async {
    var taps = 0;
    await tester.pumpWidget(host(
      Center(
        child: Pressable(
          onTap: () => taps++,
          semanticLabel: 'Call 911',
          child: const Icon(Icons.phone, size: 16),
        ),
      ),
    ));
    final size = tester.getSize(find.byType(Pressable));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));

    await tester.tap(find.byType(Pressable));
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('Pressable exposes a button with its label', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(
      Pressable(
        onTap: () {},
        semanticLabel: 'Call 911',
        child: const Icon(Icons.phone),
      ),
    ));
    expect(
      tester.getSemantics(find.bySemanticsLabel('Call 911')),
      matchesSemantics(
        label: 'Call 911',
        isButton: true,
        hasTapAction: true,
        hasFocusAction: true,
        hasEnabledState: true,
        isEnabled: true,
        isFocusable: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('CapacityMeter speaks its numbers, not just the bar',
      (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
        host(const CapacityMeter(current: 60, max: 240)));
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      tester.getSemantics(find.byType(CapacityMeter)),
      matchesSemantics(
        label: 'Occupancy',
        value: '60 of 240 people, 25 percent full',
      ),
    );
    handle.dispose();
  });

  testWidgets('confirm dialog resolves true only on confirm', (tester) async {
    bool? result;
    await tester.pumpWidget(host(
      Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await showConfirmDialog(
              context,
              title: 'Block this road?',
              message: 'Routes will avoid it.',
              confirmLabel: 'Block road',
              destructive: true,
            );
          },
          child: const Text('go'),
        ),
      ),
    ));

    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(result, isFalse);

    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Block road'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  testWidgets('animations collapse when reduced', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Builder(
          builder: (context) {
            expect(Motion.reduced(context), isTrue);
            expect(Motion.of(context, Motion.slow), Duration.zero);
            return const SizedBox();
          },
        ),
      ),
    ));
  });
}

void _noop() {}
