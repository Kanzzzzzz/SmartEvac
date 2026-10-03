import 'package:evacuation_app/data/content/alert_status.dart';
import 'package:evacuation_app/data/help/help_backend.dart';
import 'package:evacuation_app/data/help/help_outbox.dart';
import 'package:evacuation_app/data/help/help_request.dart';
import 'package:evacuation_app/domain/services/launcher_service.dart';
import 'package:evacuation_app/domain/services/location_service.dart';
import 'package:evacuation_app/presentation/screens/help/help_request_sheet.dart';
import 'package:evacuation_app/presentation/screens/help/help_status_screen.dart';
import 'package:evacuation_app/presentation/screens/home_screen.dart';
import 'package:evacuation_app/presentation/state/help_request_provider.dart';
import 'package:evacuation_app/presentation/state/shell_controller.dart';
import 'package:evacuation_app/presentation/state/user_location_provider.dart';
import 'package:evacuation_app/presentation/widgets/hold_to_confirm.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';
import 'support/help_fakes.dart';

/// The help request as the resident meets it: the button on Home, the form,
/// the privacy notice, the map for a manual position and the status screen.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  const mdrrmo = '0930 920 0205';

  Future<void> holdRequestHelp(WidgetTester tester) async {
    final gesture =
        await tester.startGesture(tester.getCenter(find.text('Request help')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 2200));
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  FilledButton? filled(WidgetTester tester, String label) {
    final found = find.ancestor(
        of: find.text(label), matching: find.bySubtype<FilledButton>());
    return found.evaluate().isEmpty
        ? null
        : tester.widget<FilledButton>(found.first);
  }

  group('on Home', () {
    Future<FakeLauncher> pumpHome(
      WidgetTester tester, {
      HelpRequestProvider? help,
      AlertStatus? alert,
    }) async {
      final geo = await loadGeo(tester);
      final db = dbWith([center(1, 'Middle Gym')]);
      final sync = fakeSync(db: db, geo: geo);
      if (alert != null) sync.debugSet(alert: alert);
      final launcher = FakeLauncher();
      await pumpScreen(
        tester,
        screen: const HomeScreen(),
        db: db,
        geo: geo,
        sync: sync,
        help: help,
        launcher: launcher,
        location: UserLocationProvider(source: FakeLocationSource()),
        shell: ShellController(),
        size: const Size(360, 2800),
      );
      return launcher;
    }

    final typhoon = alertFromDisaster(hazardType: 'typhoon', level: 'warning');

    testWidgets('is there during an alert, with the MDRRMO number and the '
        'disclaimer', (tester) async {
      final launcher = await pumpHome(tester,
          help: helpProvider(backend: FakeHelpBackend()), alert: typhoon);

      expect(find.text('Request help'), findsOneWidget);
      expect(find.text('Press and hold for 2 seconds'), findsOneWidget);
      expect(find.text('Call MDRRMO  $mdrrmo'), findsOneWidget);
      expect(find.text('This does not replace calling emergency services.'),
          findsOneWidget);

      // Tap to call: the dialer opens with the number filled in.
      await tester.tap(find.text('Call MDRRMO  $mdrrmo'));
      await tester.pump();
      expect(launcher.opened.single, telUri(mdrrmo));
      expect(launcher.opened.single.toString(), 'tel:+639309200205');
    });

    group('is hidden, with the call under it, unless an earthquake or typhoon '
        'alert is active', () {
      final quiet = <String, AlertStatus?>{
        'before any sync': null,
        'no active alert': alertFromDisaster(hazardType: 'none', level: 'normal'),
        'a typhoon back at normal':
            alertFromDisaster(hazardType: 'typhoon', level: 'normal'),
        'a fire alert': alertFromDisaster(hazardType: 'fire', level: 'evacuate'),
      };
      for (final entry in quiet.entries) {
        testWidgets(entry.key, (tester) async {
          await pumpHome(tester,
              help: helpProvider(backend: FakeHelpBackend()), alert: entry.value);
          expect(find.text('Request help'), findsNothing);
          expect(find.byType(HoldToConfirmButton), findsNothing);
          expect(find.text('Call MDRRMO  $mdrrmo'), findsNothing);
          expect(find.text('This does not replace calling emergency services.'),
              findsNothing);
          expect(find.text('Find nearest evacuation center'), findsOneWidget);
        });
      }

      for (final hazard in ['earthquake', 'typhoon']) {
        for (final level in ['advisory', 'warning', 'evacuate']) {
          testWidgets('shown for $hazard $level', (tester) async {
            await pumpHome(tester,
                help: helpProvider(backend: FakeHelpBackend()),
                alert: alertFromDisaster(hazardType: hazard, level: level));
            expect(find.text('Request help'), findsOneWidget);
            expect(find.text('Call MDRRMO  $mdrrmo'), findsOneWidget);
          });
        }
      }
    });

    testWidgets('is below it for a typhoon too', (tester) async {
      await pumpHome(
        tester,
        help: helpProvider(backend: FakeHelpBackend()),
        alert: alertFromDisaster(hazardType: 'typhoon', level: 'warning'),
      );
      expect(tester.getTopLeft(find.text('Request help')).dy,
          greaterThan(tester.getTopLeft(find.text('Find nearest evacuation center')).dy));
    });

    testWidgets('moves to the top when the synced hazard is an earthquake',
        (tester) async {
      await pumpHome(
        tester,
        help: helpProvider(backend: FakeHelpBackend()),
        alert: alertFromDisaster(hazardType: 'earthquake', level: 'warning'),
      );
      expect(find.text('Earthquake warning'), findsOneWidget);
      final help = tester.getTopLeft(find.text('Request help'));
      final shelter =
          tester.getTopLeft(find.text('Find nearest evacuation center'));
      expect(help.dy, lessThan(shelter.dy));
      // Still below the alert, which says what is going on.
      expect(help.dy, greaterThan(tester.getTopLeft(find.text('Earthquake warning')).dy));
      // And it is still there once, not duplicated.
      expect(find.text('Request help'), findsOneWidget);
    });

    testWidgets('with no server connection says so and keeps the call',
        (tester) async {
      final launcher = await pumpHome(tester, alert: typhoon); // no backend
      expect(find.textContaining('Sync is off in this build'), findsWidgets);
      expect(find.byType(HoldToConfirmButton), findsNothing);
      expect(find.text('Request help'), findsNothing);
      expect(find.text('Call MDRRMO  $mdrrmo'), findsOneWidget);
      expect(find.text('This does not replace calling emergency services.'),
          findsOneWidget);

      await tester.tap(find.text('Call MDRRMO  $mdrrmo'));
      await tester.pump();
      expect(launcher.opened.single, telUri(mdrrmo));
    });

    testWidgets('shows a request already made, one tap from its status',
        (tester) async {
      final backend = FakeHelpBackend();
      final help = helpProvider(backend: backend);
      await help.submit(const HelpDraft(
        tag: HelpTag.injured,
        location: HelpLocation(latitude: 10.95, longitude: 122.50, manual: true),
      ));
      await pumpHome(tester, help: help); // no alert any more

      // Only the request itself: no new-request button, no call.
      expect(find.text('Request help'), findsNothing);
      expect(find.text('Call MDRRMO  $mdrrmo'), findsNothing);
      expect(find.text('Your help request'), findsOneWidget);
      expect(find.text('Sent, not yet confirmed by MDRRMO'), findsOneWidget);
      await tester.tap(find.text('Your help request'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Your help request'), findsWidgets);
      expect(find.text('Problem'), findsOneWidget);
      expect(find.text('Injured'), findsOneWidget);
    });
  });

  group('the form', () {
    late FakeHelpBackend backend;
    late HelpRequestProvider help;

    Future<void> pumpSheet(
      WidgetTester tester, {
      FakeLocationSource? source,
      HelpRequestProvider? provider,
    }) async {
      backend = FakeHelpBackend();
      help = provider ?? helpProvider(backend: backend);
      final geo = await loadGeo(tester);
      await pumpScreen(
        tester,
        screen: HelpRequestSheet(tileProvider: BlankTiles()),
        db: dbWith(const []),
        geo: geo,
        help: help,
        location: UserLocationProvider(source: source ?? FakeLocationSource()),
        shell: ShellController(),
        size: const Size(360, 2200),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('offers the four tags, a note and a contact', (tester) async {
      await pumpSheet(tester);
      for (final label in ['Trapped', 'Injured', 'Stranded', 'Other']) {
        expect(find.widgetWithText(ChoiceChip, label), findsOneWidget);
      }
      expect(find.text('Note (optional)'), findsOneWidget);
      expect(find.text('Contact (optional)'), findsOneWidget);
    });

    testWidgets('the note stops at 280 characters and the contact at 30',
        (tester) async {
      await pumpSheet(tester);
      final note = find.widgetWithText(TextField, 'Note (optional)');
      final contact = find.widgetWithText(TextField, 'Contact (optional)');
      await tester.enterText(note, 'n' * 300);
      await tester.enterText(contact, 'c' * 50);
      await tester.pump();
      expect(tester.widget<TextField>(note).controller!.text.length, 280);
      expect(tester.widget<TextField>(contact).controller!.text.length, 30);
      expect(find.text('280/280'), findsOneWidget);
      expect(find.text('30/30'), findsOneWidget);
    });

    testWidgets('shows the GPS position with its accuracy and age',
        (tester) async {
      await pumpSheet(tester,
          source: FakeLocationSource()
            ..accuracyM = 12
            ..fixAge = const Duration(seconds: 30));
      expect(find.text('GPS position'), findsOneWidget);
      expect(find.textContaining('Accurate to about 12 m'), findsOneWidget);
      expect(find.textContaining('fix 30 s ago'), findsOneWidget);
    });

    testWidgets('warns about an old or rough fix, and sends it with its real '
        'age', (tester) async {
      await pumpSheet(tester,
          source: FakeLocationSource()
            ..accuracyM = 340
            ..fixAge = const Duration(minutes: 7));
      expect(find.textContaining('about 340 m'), findsOneWidget);
      expect(find.textContaining('fix 7 min ago'), findsOneWidget);
      expect(find.textContaining('out of date'), findsOneWidget);

      await tester.tap(find.text('Injured'));
      await tester.pump();
      await tester.tap(find.text('Send request').first);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Send request').last); // the privacy notice
      await tester.pump(const Duration(milliseconds: 500));

      final sent = backend.submitted.single;
      expect(sent.accuracyM, 340);
      expect(DateTime.now().difference(sent.fixTime!).inMinutes, 7);
      expect(sent.manualLocation, isFalse);
    });

    testWidgets('Send waits for a tag and a position', (tester) async {
      await pumpSheet(tester);
      expect(filled(tester, 'Send request')!.onPressed, isNull,
          reason: 'no tag yet');
      expect(find.text('Choose what is happening.'), findsOneWidget);
      await tester.tap(find.text('Stranded'));
      await tester.pump();
      expect(filled(tester, 'Send request')!.onPressed, isNotNull);
    });

    testWidgets('without a fix it never makes up a position: the person marks '
        'the map, and the request is manual', (tester) async {
      final source = FakeLocationSource(
        status: LocationStatus.permissionDenied,
        position: null,
        grantOnRequest: false,
      );
      await pumpSheet(tester, source: source);

      expect(find.text('No GPS position'), findsOneWidget);
      expect(find.text('Mark on the map'), findsOneWidget);
      await tester.tap(find.text('Trapped'));
      await tester.pump();
      expect(filled(tester, 'Send request')!.onPressed, isNull,
          reason: 'a tag is not enough without a position');
      expect(find.text('Mark where you are on the map to send.'), findsOneWidget);
      expect(backend.submitted, isEmpty);

      // Tap the map where the person is.
      await tester.tap(find.text('Mark on the map'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Mark where you are'), findsOneWidget);
      expect(find.text('Use this spot'), findsOneWidget);
      expect(
          tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Use this spot')).onPressed,
          isNull,
          reason: 'nothing is chosen until the map is tapped');
      await tester.tapAt(tester.getCenter(find.byType(Scaffold).last));
      await tester.pump(const Duration(milliseconds: 400)); // the map waits for a double tap
      await tester.tap(find.text('Use this spot'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Marked on the map'), findsOneWidget);
      expect(filled(tester, 'Send request')!.onPressed, isNotNull);

      await tester.tap(find.text('Send request').first);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Send request').last);
      await tester.pump(const Duration(milliseconds: 500));

      final sent = backend.submitted.single;
      expect(sent.manualLocation, isTrue);
      expect(sent.accuracyM, isNull);
      expect(sent.fixTime, isNull);
      // Inside the area the map allows, not a default or a made-up spot.
      expect(sent.latitude, inInclusiveRange(10.93, 10.97));
      expect(sent.longitude, inInclusiveRange(122.48, 122.52));
    });

    testWidgets('a position outside Janiuay cannot be sent', (tester) async {
      await pumpSheet(tester,
          source: FakeLocationSource(position: const LatLng(14.5995, 120.9842)));
      await tester.tap(find.text('Other'));
      await tester.pump();
      expect(find.textContaining('outside Janiuay'), findsWidgets);
      expect(filled(tester, 'Send request')!.onPressed, isNull);
      expect(find.text('Mark on map instead'), findsOneWidget);
    });

    testWidgets('the privacy notice comes before the first send, and only '
        'then', (tester) async {
      await pumpSheet(tester);
      await tester.tap(find.text('Injured'));
      await tester.enterText(
          find.widgetWithText(TextField, 'Note (optional)'), 'TEST note');
      await tester.pump();

      await tester.tap(find.text('Send request').first);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Before you send'), findsOneWidget);
      expect(find.text('What is sent'), findsOneWidget);
      expect(find.text('Who sees it'), findsOneWidget);
      expect(find.text('Why'), findsOneWidget);
      expect(find.textContaining('Janiuay MDRRMO officers'), findsOneWidget);
      expect(backend.submitted, isEmpty, reason: 'nothing is sent before they '
          'have read it');

      // Cancel: still nothing sent, and the notice will come again.
      await tester.tap(find.text('Cancel'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(backend.submitted, isEmpty);
      expect(await help.privacyAcknowledged(), isFalse);

      await tester.tap(find.text('Send request').first);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Send request').last);
      await tester.pump(const Duration(milliseconds: 500));
      expect(backend.submitted, hasLength(1));
      expect(backend.submitted.single.note, 'TEST note');
      expect(await help.privacyAcknowledged(), isTrue);
    });

    testWidgets('once seen, the privacy notice does not come back',
        (tester) async {
      SharedPreferences.setMockInitialValues(
          {HelpIdentity.privacyKey: true});
      await pumpSheet(tester);
      await tester.tap(find.text('Trapped'));
      await tester.pump();
      await tester.tap(find.text('Send request').first);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Before you send'), findsNothing);
      expect(backend.submitted, hasLength(1));
      expect(backend.submitted.single.tag, HelpTag.trapped);
    });
  });

  group('from Home to the status screen', () {
    testWidgets('hold, fill in, send: the screen says it was sent, not that '
        'help is coming', (tester) async {
      SharedPreferences.setMockInitialValues({HelpIdentity.privacyKey: true});
      final backend = FakeHelpBackend();
      final help = helpProvider(backend: backend);
      final geo = await loadGeo(tester);
      final db = dbWith([center(1, 'Middle Gym')]);
      final sync = fakeSync(db: db, geo: geo)
        ..debugSet(
            alert: alertFromDisaster(hazardType: 'earthquake', level: 'warning'));
      await pumpScreen(
        tester,
        screen: const HomeScreen(),
        db: db,
        geo: geo,
        sync: sync,
        help: help,
        location: UserLocationProvider(source: FakeLocationSource()),
        shell: ShellController(),
        size: const Size(360, 2800),
      );

      await holdRequestHelp(tester);
      expect(find.text('What is happening?'), findsOneWidget);
      await tester.tap(find.text('Trapped'));
      await tester.pump();
      await tester.tap(find.text('Send request'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(backend.submitted, hasLength(1));
      expect(find.text('Your help request'), findsWidgets);
      expect(find.text('Sent, not yet confirmed by MDRRMO'), findsWidgets);
      expect(find.textContaining('If life-threatening, also call $mdrrmo'),
          findsOneWidget);
      expect(find.text('Received by MDRRMO'), findsNothing);
      expect(find.text('MDRRMO is responding'), findsNothing);
    });
  });

  group('the status screen', () {
    const draft = HelpDraft(
      tag: HelpTag.stranded,
      location: HelpLocation(latitude: 10.9501, longitude: 122.5029, accuracyM: 9),
      note: 'TEST roof',
    );

    Future<void> openStatus(WidgetTester tester, HelpRequestProvider help) async {
      final geo = await loadGeo(tester);
      await pumpScreen(
        tester,
        screen: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const HelpStatusScreen())),
              child: const Text('open status'),
            ),
          ),
        ),
        db: dbWith(const []),
        geo: geo,
        help: help,
        location: UserLocationProvider(source: FakeLocationSource()),
        shell: ShellController(),
      );
      await tester.tap(find.text('open status'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('a request still on the phone is "Queued, not sent yet"',
        (tester) async {
      final backend = FakeHelpBackend()..down = const HelpOfflineFailure();
      final help = helpProvider(backend: backend);
      await help.submit(draft);
      await openStatus(tester, help);

      expect(find.text('Queued, not sent yet'), findsOneWidget);
      expect(find.textContaining('No connection right now'), findsOneWidget);
      expect(find.text('Sent, not yet confirmed by MDRRMO'), findsNothing);
      expect(find.text('Received by MDRRMO'), findsNothing);
      expect(find.text('Call MDRRMO  $mdrrmo'), findsOneWidget);
      // What was captured is shown back.
      expect(find.text('Stranded'), findsOneWidget);
      expect(find.text('TEST roof'), findsOneWidget);
      expect(find.textContaining('10.95010, 122.50290'), findsOneWidget);
    });

    testWidgets('asks the server every 10 seconds while open and shows each '
        'status the server gives', (tester) async {
      final backend = FakeHelpBackend();
      final help = helpProvider(backend: backend);
      final sent = await help.submit(draft);
      await openStatus(tester, help);
      expect(find.text('Sent, not yet confirmed by MDRRMO'), findsOneWidget);
      expect(backend.statusCalls, hasLength(1), reason: 'once on opening');

      await tester.pump(const Duration(seconds: 9));
      expect(backend.statusCalls, hasLength(1));
      backend.serverStatus[sent.requestId] = HelpStatus.acknowledged;
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(backend.statusCalls, hasLength(2));
      expect(find.text('Received by MDRRMO'), findsOneWidget);
      expect(find.text('Sent, not yet confirmed by MDRRMO'), findsNothing);

      backend.serverStatus[sent.requestId] = HelpStatus.responding;
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(backend.statusCalls, hasLength(3));
      expect(find.text('MDRRMO is responding'), findsOneWidget);

      backend.serverStatus[sent.requestId] = HelpStatus.resolved;
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(find.text('Resolved'), findsOneWidget);

      await tester.pump(const Duration(seconds: 30));
      expect(backend.statusCalls, hasLength(4),
          reason: 'a finished request is not asked about again');
    });

    testWidgets('stops asking when the screen is closed', (tester) async {
      final backend = FakeHelpBackend();
      final help = helpProvider(backend: backend);
      await help.submit(draft);
      await openStatus(tester, help);
      expect(backend.statusCalls, hasLength(1));

      await tester.pageBack();
      await tester.pumpAndSettle(); // the screen is closed and taken out of the tree
      expect(find.byType(HelpStatusScreen), findsNothing);
      await tester.pump(const Duration(seconds: 60));
      expect(backend.statusCalls, hasLength(1));
    });

    testWidgets('offline, it keeps the last status and says it cannot reach '
        'the server', (tester) async {
      final backend = FakeHelpBackend();
      final help = helpProvider(backend: backend);
      final sent = await help.submit(draft);
      backend.serverStatus[sent.requestId] = HelpStatus.acknowledged;
      await openStatus(tester, help);
      expect(find.text('Received by MDRRMO'), findsOneWidget);

      backend.down = const HelpOfflineFailure();
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(find.text('Received by MDRRMO'), findsOneWidget);
      expect(find.textContaining("Can't reach the server"), findsOneWidget);
    });

    testWidgets('"I\'m okay now" removes a request that never left the phone',
        (tester) async {
      final store = MemoryHelpOutbox();
      final backend = FakeHelpBackend();
      final help = helpProvider(store: store, backend: backend);
      await store.save(HelpRequestRecord(
        requestId: 'never-sent',
        deviceId: 'd',
        tag: HelpTag.other,
        latitude: 10.95,
        longitude: 122.5,
        createdAt: DateTime(2026, 10, 2),
      ));
      await help.load();
      await openStatus(tester, help);
      expect(find.text('Queued, not sent yet'), findsOneWidget);

      await tester.tap(find.text("I'm okay now"));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Cancel your help request?'), findsOneWidget);
      await tester.tap(find.text("I'm okay now").last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(help.requests, isEmpty);
      expect(store.rows, isEmpty);
      expect(backend.cancelCalls, isEmpty, reason: 'it never reached the server');
      expect(find.text('Your help request'), findsNothing,
          reason: 'the screen closed');
    });

    testWidgets('"I\'m okay now" on a sent request cancels it on the server',
        (tester) async {
      final backend = FakeHelpBackend();
      final help = helpProvider(backend: backend);
      final sent = await help.submit(draft);
      await openStatus(tester, help);

      await tester.tap(find.text("I'm okay now"));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text("I'm okay now").last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(backend.cancelCalls, [sent.requestId]);
      expect(find.text('Cancelled'), findsOneWidget);
      expect(find.textContaining('MDRRMO has been told you are okay'),
          findsOneWidget);
      expect(find.text("I'm okay now"), findsNothing);
      expect(find.text('Remove from this phone'), findsOneWidget);
    });

    testWidgets('"I\'m okay now" offline says so, and the request stays open',
        (tester) async {
      final backend = FakeHelpBackend();
      final help = helpProvider(backend: backend);
      await help.submit(draft);
      await openStatus(tester, help);

      backend.down = const HelpOfflineFailure();
      await tester.tap(find.text("I'm okay now"));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text("I'm okay now").last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.textContaining("You're offline"), findsOneWidget);
      expect(find.textContaining('still open'), findsOneWidget);
      expect(find.text('Sent, not yet confirmed by MDRRMO'), findsOneWidget);
      expect(find.text('Cancelled'), findsNothing);
      expect(find.text("I'm okay now"), findsOneWidget,
          reason: 'it can be tried again');
    });

    testWidgets('a request the server refused is shown as "Not sent" with '
        'its reason', (tester) async {
      final backend = FakeHelpBackend()
        ..failures.add(const HelpValidationFailure(
            'Location is outside the Janiuay area'));
      final help = helpProvider(backend: backend);
      await help.submit(draft);
      await openStatus(tester, help);

      expect(find.text('Not sent'), findsOneWidget);
      expect(find.text('Location is outside the Janiuay area'), findsOneWidget);
      expect(find.text("I'm okay now"), findsNothing);
      expect(find.text('Change it and try again'), findsOneWidget);
    });
  });
}
