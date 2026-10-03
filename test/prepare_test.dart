import 'package:evacuation_app/data/models/family_plan.dart';
import 'package:evacuation_app/domain/services/location_service.dart';
import 'package:evacuation_app/presentation/screens/home_screen.dart';
import 'package:evacuation_app/presentation/screens/prepare/prepare_screen.dart';
import 'package:evacuation_app/presentation/state/preparedness_provider.dart';
import 'package:evacuation_app/presentation/state/settings_provider.dart';
import 'package:evacuation_app/presentation/state/shell_controller.dart';
import 'package:evacuation_app/presentation/state/user_location_provider.dart';
import 'package:evacuation_app/presentation/widgets/tip_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';

/// A saved plan with two people to reach.
const _twoPeople = FamilyPlan(
  meetingPlace: 'Janiuay Plaza',
  contacts: [
    EmergencyContact(name: 'Nanay', phone: '0917 123 4567'),
    EmergencyContact(name: 'Tatay', phone: '0918 999 8888'),
  ],
);

Future<TestBed> pumpPrepare(
  WidgetTester tester, {
  UserLocationProvider? location,
  PreparednessProvider? prep,
  SettingsProvider? settings,
  FakeLauncher? launcher,
  double textScale = 1.0,
  Widget screen = const PrepareScreen(),
  ShellController? shell,
}) async {
  final geo = await loadGeo(tester);
  return pumpScreen(
    tester,
    screen: screen,
    db: dbWith(const []),
    geo: geo,
    location:
        location ?? UserLocationProvider(source: FakeLocationSource()),
    shell: shell ?? ShellController(),
    prep: prep,
    settings: settings,
    launcher: launcher,
    textScale: textScale,
    size: const Size(360, 3200),
  );
}

Future<void> settle(WidgetTester tester) => tester.pumpAndSettle(
      const Duration(milliseconds: 100),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Prepare tab', () {
    testWidgets('offers guides, checklist, family plan, warnings and numbers',
        (tester) async {
      await pumpPrepare(tester);
      expect(find.text('Prepare'), findsOneWidget);
      expect(find.text('Your readiness'), findsOneWidget);
      for (final hazard in [
        'Typhoon',
        'Flood',
        'Earthquake',
        'Landslide',
        'Fire',
      ]) {
        expect(find.text(hazard), findsOneWidget, reason: hazard);
      }
      expect(find.text('Go-bag checklist'), findsOneWidget);
      expect(find.text('0 of 12 packed'), findsOneWidget);
      expect(find.text('Family plan'), findsOneWidget);
      expect(find.text('Understand warnings'), findsOneWidget);
      expect(find.text('911'), findsOneWidget);
      expect(find.text('143'), findsOneWidget);
    });

    testWidgets('lays out at 200% text without overflow', (tester) async {
      await pumpPrepare(tester, textScale: 2.0);
      expect(tester.takeException(), isNull);
    });
  });

  group('hazard guides', () {
    testWidgets('open with all four groups and count as read', (tester) async {
      final bed = await pumpPrepare(tester);
      expect(bed.prep.hasReadAGuide, isFalse);

      await tester.tap(find.text('Flood'));
      await settle(tester);

      expect(find.text('Before'), findsOneWidget);
      expect(find.text('During'), findsOneWidget);
      expect(find.text('After'), findsOneWidget);
      expect(find.text('Do not'), findsOneWidget);
      expect(find.textContaining('Move to higher ground right away'),
          findsOneWidget);
      expect(find.textContaining('Always follow instructions'), findsOneWidget);
      expect(bed.prep.hasReadAGuide, isTrue);
      // English needs no translation notice.
      expect(find.textContaining('translation has not been reviewed'),
          findsNothing);
    });

    testWidgets('follow the chosen language and say when it is unreviewed',
        (tester) async {
      final settings = SettingsProvider()..setLanguage(AppLanguage.hil);
      await pumpPrepare(tester, settings: settings);

      // The grid is in Hiligaynon too ("Linog" is earthquake).
      expect(find.text('Linog'), findsOneWidget);
      await tester.tap(find.text('Linog'));
      await settle(tester);

      expect(find.text('Antes'), findsOneWidget);
      expect(find.text('Samtang'), findsOneWidget);
      expect(find.textContaining('DAPA'), findsOneWidget);
      expect(find.textContaining('translation has not been reviewed'),
          findsOneWidget);
    });

    testWidgets('lay out at 200% text without overflow', (tester) async {
      await pumpPrepare(tester, textScale: 2.0);
      await tester.tap(find.text('Typhoon'));
      await settle(tester);
      expect(tester.takeException(), isNull);
    });
  });

  group('go-bag', () {
    testWidgets('checking items fills the ring and is remembered',
        (tester) async {
      final bed = await pumpPrepare(tester);
      await tester.tap(find.text('0 of 12 packed'));
      await settle(tester);

      expect(find.text('0/12'), findsOneWidget);
      await tester.tap(find.text('Drinking water'));
      await tester.tap(find.text('First-aid kit'));
      await settle(tester);

      expect(find.text('2/12'), findsOneWidget);
      expect(bed.prep.isPacked('water'), isTrue);
      expect(bed.prep.isPacked('firstaid'), isTrue);

      // Back on the tab, the card shows the same progress.
      await tester.pageBack();
      await settle(tester);
      expect(find.text('2 of 12 packed'), findsOneWidget);
    });

    testWidgets('Start over asks first and only then clears', (tester) async {
      final bed = await pumpPrepare(tester);
      await tester.tap(find.text('0 of 12 packed'));
      await settle(tester);
      await tester.tap(find.text('Drinking water'));
      await settle(tester);

      await tester.tap(find.text('Start over'));
      await settle(tester);
      expect(find.text('Start the checklist over?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(bed.prep.isPacked('water'), isTrue);

      await tester.tap(find.text('Start over'));
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Start over'));
      await settle(tester);
      expect(bed.prep.isPacked('water'), isFalse);
    });
  });

  group('family plan', () {
    testWidgets('is saved as you type, with no Save button', (tester) async {
      final bed = await pumpPrepare(tester);
      await tester.tap(find.text('Set up'));
      await settle(tester);
      expect(find.text('Save'), findsNothing);

      await tester.enterText(
          find.widgetWithText(TextField, 'Where will we meet?'),
          'Janiuay Plaza');
      await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Nanay');
      await tester.enterText(
          find.widgetWithText(TextField, 'Phone number'), '0917 123 4567');
      await tester.pump(const Duration(milliseconds: 700));

      expect(bed.prep.plan.meetingPlace, 'Janiuay Plaza');
      expect(bed.prep.plan.contacts.single.name, 'Nanay');
      expect(bed.prep.plan.isComplete, isTrue);
    });

    testWidgets('leaving right after typing still saves', (tester) async {
      final bed = await pumpPrepare(tester);
      await tester.tap(find.text('Set up'));
      await settle(tester);
      await tester.enterText(
          find.widgetWithText(TextField, 'Where will we meet?'), 'Gym');
      await tester.pageBack();
      await settle(tester);
      expect(bed.prep.plan.meetingPlace, 'Gym');
    });

    testWidgets('removing a person can be undone', (tester) async {
      final prep = PreparednessProvider()
        ..savePlan(_twoPeople);
      await pumpPrepare(tester, prep: prep);
      await tester.tap(find.text('Edit'));
      await settle(tester);
      expect(find.text('Remove person 2'), findsOneWidget);

      await tester.tap(find.text('Remove person 2'));
      // Let the snack bar finish sliding in so its button can be tapped.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Remove person 2'), findsNothing);
      expect(prep.plan.contacts, hasLength(1));

      await tester.tap(find.text('Undo'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(prep.plan.contacts, hasLength(2));
      expect(prep.plan.contacts.last.name, 'Tatay');
    });
  });

  group('calling and texting', () {
    testWidgets('a hotline opens the dialer with the number', (tester) async {
      final launcher = FakeLauncher();
      await pumpPrepare(tester, launcher: launcher);
      await tester.ensureVisible(find.widgetWithText(FilledButton, '911'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '911'));
      await tester.pump();
      expect(launcher.opened.single.toString(), 'tel:911');
    });

    testWidgets('the MDRRMO number is shown as written and dials in +63 form',
        (tester) async {
      final launcher = FakeLauncher();
      await pumpPrepare(tester, launcher: launcher);
      final button = find.widgetWithText(FilledButton, '0930 920 0205');
      await tester.ensureVisible(button);
      await tester.pump();
      await tester.tap(button);
      await tester.pump();
      expect(launcher.opened.single.toString(), 'tel:+639309200205');
    });

    testWidgets('says so when the phone cannot make calls', (tester) async {
      final launcher = FakeLauncher()..succeed = false;
      await pumpPrepare(tester, launcher: launcher);
      await tester.ensureVisible(find.widgetWithText(FilledButton, '143'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '143'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('dial 143 yourself'), findsOneWidget);
    });

    testWidgets('hotline buttons are labeled for screen readers',
        (tester) async {
      final handle = tester.ensureSemantics();
      await pumpPrepare(tester);
      expect(find.bySemanticsLabel('Call National Emergency Hotline, 911'),
          findsOneWidget);
      handle.dispose();
    });

    testWidgets('I am safe texts the saved contacts with the location',
        (tester) async {
      final launcher = FakeLauncher();
      final prep = PreparednessProvider()
        ..savePlan(_twoPeople);
      final location = UserLocationProvider(
        source: FakeLocationSource(position: const LatLng(10.94686, 122.50321)),
      );
      await location.refresh();
      await pumpPrepare(
        tester,
        launcher: launcher,
        prep: prep,
        location: location,
      );

      await tester.tap(find.text('I am safe'));
      await tester.pump();

      final uri = launcher.opened.single;
      expect(uri.scheme, 'sms');
      final text = Uri.decodeComponent(uri.toString());
      expect(text, startsWith('sms:09171234567,09189998888?body='));
      expect(text, contains('I am safe.'));
      expect(text, contains('https://maps.google.com/?q=10.94686,122.50321'));
    });

    testWidgets('I need help works with no contacts and no location',
        (tester) async {
      final launcher = FakeLauncher();
      await pumpPrepare(
        tester,
        launcher: launcher,
        location: UserLocationProvider(
          source: FakeLocationSource(
              status: LocationStatus.serviceOff, position: null),
        ),
      );
      await tester.tap(find.text('I need help'));
      await tester.pump();

      final text = Uri.decodeComponent(launcher.opened.single.toString());
      expect(text, startsWith('sms:?body=I need help.'));
      expect(text, isNot(contains('maps.google.com')));
    });

    testWidgets('texts follow the chosen language', (tester) async {
      final launcher = FakeLauncher();
      await pumpPrepare(
        tester,
        launcher: launcher,
        settings: SettingsProvider()..setLanguage(AppLanguage.fil),
      );
      await tester.tap(find.text('I am safe'));
      await tester.pump();
      expect(Uri.decodeComponent(launcher.opened.single.toString()),
          contains('Ligtas ako.'));
    });
  });

  group('warnings', () {
    testWidgets('explain every wind signal and rainfall color', (tester) async {
      await pumpPrepare(tester);
      // The whole card is the button.
      await tester.tap(find.textContaining('Wind signals and rainfall'));
      await settle(tester);

      for (var level = 1; level <= 5; level++) {
        expect(find.text('Signal No. $level'), findsOneWidget);
      }
      expect(find.text('Yellow warning'), findsOneWidget);
      expect(find.text('Orange warning'), findsOneWidget);
      expect(find.text('Red warning'), findsOneWidget);
      expect(find.textContaining('185 km/h or more'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Home', () {
    testWidgets('shows a tip, readiness and emergency numbers',
        (tester) async {
      final launcher = FakeLauncher();
      await pumpPrepare(
        tester,
        screen: const HomeScreen(),
        launcher: launcher,
      );
      expect(find.text('Safety tip'), findsOneWidget);
      expect(find.text('Your readiness'), findsOneWidget);
      expect(find.text('Emergency numbers'), findsOneWidget);

      // Home's call buttons are real: they reach the dialer.
      await tester.ensureVisible(find.widgetWithText(FilledButton, '911'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '911'));
      await tester.pump();
      expect(launcher.opened.single.toString(), 'tel:911');
    });

    testWidgets('Another tip changes the tip', (tester) async {
      await pumpPrepare(tester, screen: const HomeScreen());
      String currentTip() => tester
          .widget<Text>(find.descendant(
            of: find.byType(TipCard),
            matching: find.byType(Text),
          ).at(1))
          .data!;

      final before = currentTip();
      await tester.ensureVisible(find.text('Another tip'));
      await tester.pump();
      await tester.tap(find.text('Another tip'));
      await tester.pumpAndSettle(); // the old tip fades out first
      expect(currentTip(), isNot(before));
    });

    testWidgets('the tip is in the chosen language', (tester) async {
      await pumpPrepare(
        tester,
        screen: const HomeScreen(),
        settings: SettingsProvider()..setLanguage(AppLanguage.fil),
      );
      final tip = tester
          .widget<Text>(find.descendant(
            of: find.byType(TipCard),
            matching: find.byType(Text),
          ).at(1))
          .data!;
      // No English tip text starts this way; Filipino tips are distinct.
      expect(tip, isNot(startsWith('Keep')));
      expect(tip, isNotEmpty);
    });

    testWidgets('readiness moves as the household prepares', (tester) async {
      final prep = PreparednessProvider();
      await pumpPrepare(tester, screen: const HomeScreen(), prep: prep);
      expect(find.text('Next: pack your go-bag'), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);

      for (final id in [
        'water', 'food', 'firstaid', 'medicine', 'documents', 'flashlight',
        'powerbank', 'radio', 'clothes', 'hygiene', 'whistle', 'cash',
      ]) {
        prep.setPacked(id, true);
      }
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Next: make your family plan'), findsOneWidget);
      expect(find.text('25%'), findsOneWidget);
    });
  });
}
