import 'package:evacuation_app/data/admin/admin_backend.dart';
import 'package:evacuation_app/data/models/evacuation_center.dart';
import 'package:evacuation_app/data/models/road_status_record.dart';
import 'package:evacuation_app/presentation/screens/admin/admin_roads_tab.dart';
import 'package:evacuation_app/presentation/screens/admin_dashboard_screen.dart';
import 'package:evacuation_app/presentation/screens/admin_login_screen.dart';
import 'package:evacuation_app/presentation/state/database_provider.dart';
import 'package:evacuation_app/presentation/state/road_status_provider.dart';
import 'package:evacuation_app/presentation/theme/app_theme.dart';
import 'package:evacuation_app/presentation/widgets/app_card.dart';
import 'package:evacuation_app/presentation/widgets/area_notice.dart';
import 'package:evacuation_app/presentation/widgets/status_chip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/admin_fakes.dart';
import 'support/fakes.dart';

EvacuationCenter _center(
  int id,
  String name, {
  int capacity = 100,
  int occupancy = 0,
  String status = CenterStatus.open,
  bool isShelter = true,
}) =>
    center(id, name,
        capacity: capacity,
        occupancy: occupancy,
        status: status,
        isShelter: isShelter);

List<EvacuationCenter> _fixture() => [
      _center(1, 'Alpha Gym', occupancy: 20),
      _center(2, 'Bravo School',
          capacity: 50, occupancy: 50, status: CenterStatus.full),
      _center(3, 'Charlie Plaza', status: CenterStatus.closed),
    ];

Future<AdminBed> pumpAdmin(
  WidgetTester tester, {
  List<EvacuationCenter>? centers,
  bool signedIn = true,
  double textScale = 1.0,
  Widget home = const AdminDashboardScreen(),
  RoadStatusProvider? roads,
  AdminBed? bed,
  Map<int, LatLng> positions = const {},
}) async {
  tester.view.physicalSize = const Size(360, 4200) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  bed ??= AdminBed(centers ?? _fixture(),
      signedIn: signedIn, positions: positions);
  final geo = await loadGeo(tester);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: bed.db),
        ChangeNotifierProvider.value(value: geo),
        ChangeNotifierProvider.value(value: roads ?? RoadStatusProvider()),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: home,
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 900));
  addTearDown(() async => tester.pumpWidget(const SizedBox()));
  return bed;
}

Future<void> openTab(WidgetTester tester, String label) async {
  await tester.tap(find.descendant(
    of: find.byType(NavigationBar),
    matching: find.textContaining(label),
  ));
  await tester.pump(const Duration(milliseconds: 500));
}

Finder cardOf(String name) => find
    .ancestor(of: find.text(name), matching: find.byType(AppCard))
    .first;

Finder inCard(String name, Finder f) =>
    find.descendant(of: cardOf(name), matching: f);

Finder statusChip(String name, String status) =>
    inCard(name, find.widgetWithText(ChoiceChip, status));

Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

EvacuationCenter live(AdminBed bed, String name) => bed.db.evacuationCenters
    .firstWhere((c) => c.centerName == name);

/// The IconButton behind a tooltip (the tooltip finder returns the Tooltip).
IconButton buttonWithTooltip(WidgetTester tester, String tooltip) =>
    tester.widget<IconButton>(find.ancestor(
      of: find.byTooltip(tooltip),
      matching: find.byType(IconButton),
    ));

void main() {
  // Signing in and out saves the session in SharedPreferences.
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Overview', () {
    testWidgets('shows the numbers that matter', (tester) async {
      await pumpAdmin(tester);
      await tester.pump(const Duration(seconds: 1)); // numbers count up

      expect(find.text('People sheltered'), findsOneWidget);
      expect(find.text('70'), findsOneWidget); // 20 + 50 + 0
      expect(find.text('of 250 places'), findsOneWidget);
      expect(find.text('80'), findsOneWidget); // free, closed centers excluded
      expect(find.text('Centers open'), findsOneWidget);
      expect(find.text('of 3'), findsOneWidget);
      expect(find.text('Roads not open'), findsOneWidget);
    });

    testWidgets('search narrows the list and explains an empty result',
        (tester) async {
      await pumpAdmin(tester);
      await tester.enterText(
          find.widgetWithText(TextField, 'Search centers'), 'brav');
      await tester.pump();
      expect(find.text('Bravo School'), findsOneWidget);
      expect(find.text('Alpha Gym'), findsNothing);

      await tester.enterText(
          find.widgetWithText(TextField, 'Search centers'), 'zzz');
      await tester.pump();
      expect(find.textContaining('No center matches'), findsOneWidget);

      await tester.tap(find.text('Clear search').last);
      await tester.pump();
      expect(find.text('Alpha Gym'), findsOneWidget);
    });

    testWidgets('an empty list says so instead of showing nothing',
        (tester) async {
      await pumpAdmin(tester, centers: const []);
      expect(find.text('No evacuation centers'), findsOneWidget);
    });

    testWidgets('lays out at 200% text without overflow', (tester) async {
      await pumpAdmin(tester, textScale: 2.0);
      expect(tester.takeException(), isNull);
    });
  });

  group('center status', () {
    testWidgets('Full is saved, logged and can be undone', (tester) async {
      final bed = await pumpAdmin(tester);
      await tester.tap(statusChip('Alpha Gym', 'Full'));
      await settle(tester);

      expect(live(bed, 'Alpha Gym').currentStatus, CenterStatus.full);
      // The server is told the server's id (101), not the local one (1).
      expect(bed.writes, ['setCenterStatus 101 full']);
      expect(bed.backend.serverCenters[101]!.status, 'full');
      expect(find.text('Alpha Gym is now Full'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(live(bed, 'Alpha Gym').currentStatus, CenterStatus.open);
      expect(bed.writes.last, 'setCenterStatus 101 open');
    });

    testWidgets('closing a center asks first, and Cancel changes nothing',
        (tester) async {
      final bed = await pumpAdmin(tester);
      await tester.tap(statusChip('Alpha Gym', 'Closed'));
      await tester.pumpAndSettle();
      expect(find.text('Close Alpha Gym?'), findsOneWidget);
      expect(find.textContaining('no longer be routed here'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(live(bed, 'Alpha Gym').currentStatus, CenterStatus.open);
      expect(bed.writes, isEmpty);

      await tester.tap(statusChip('Alpha Gym', 'Closed'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Close center'));
      await settle(tester);
      expect(live(bed, 'Alpha Gym').currentStatus, CenterStatus.closed);
    });

    testWidgets('a center at capacity cannot be reopened, and says why',
        (tester) async {
      final bed = await pumpAdmin(tester);
      await tester.tap(statusChip('Bravo School', 'Open'));
      await settle(tester);

      expect(live(bed, 'Bravo School').currentStatus, CenterStatus.full);
      expect(find.text('Bravo School is at capacity, so it stays Full'),
          findsOneWidget);
    });

    testWidgets('the chips show Full as Full, not as Closed', (tester) async {
      await pumpAdmin(tester);
      final selected = tester
          .widgetList<ChoiceChip>(find.descendant(
            of: cardOf('Bravo School'),
            matching: find.byType(ChoiceChip),
          ))
          .where((c) => c.selected)
          .toList();
      expect(selected, hasLength(1));
      expect((selected.single.label as Text).data, 'Full');
    });
  });

  group('occupancy', () {
    testWidgets('add one person, then undo', (tester) async {
      final bed = await pumpAdmin(tester);
      await tester.tap(find.byTooltip('Add 1 person to Alpha Gym'));
      await settle(tester);

      expect(live(bed, 'Alpha Gym').currentOccupancy, 21);
      expect(bed.writes, ['adjustOccupancy 101 1']);
      expect(find.text('Added 1 person to Alpha Gym'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(live(bed, 'Alpha Gym').currentOccupancy, 20);
      expect(bed.writes.last, 'adjustOccupancy 101 -1');
    });

    testWidgets('the buttons stop at zero and at capacity', (tester) async {
      await pumpAdmin(tester);
      // Charlie is empty, Bravo is full.
      expect(
        buttonWithTooltip(tester, 'Remove 1 person from Charlie Plaza')
            .onPressed,
        isNull,
      );
      expect(
        buttonWithTooltip(tester, 'Add 1 person to Bravo School').onPressed,
        isNull,
      );
      // ...while the buttons that can act are live.
      expect(buttonWithTooltip(tester, 'Add 1 person to Alpha Gym').onPressed,
          isNotNull);
    });

    testWidgets('reaching capacity marks the center Full automatically',
        (tester) async {
      final bed = await pumpAdmin(tester, centers: [
        _center(1, 'Tiny Hall', capacity: 2, occupancy: 1),
      ]);
      await tester.tap(find.byTooltip('Add 1 person to Tiny Hall'));
      await settle(tester);

      expect(live(bed, 'Tiny Hall').currentStatus, CenterStatus.full);
      expect(bed.backend.log.map((e) => e.action),
          contains('CENTER_AUTO_STATUS'));
    });

    testWidgets('bulk add is checked against the free places',
        (tester) async {
      final bed = await pumpAdmin(tester);
      await tester.tap(inCard('Alpha Gym', find.text('Add or remove many')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).last, '500');
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pump();
      expect(find.text('Only 80 places are free.'), findsOneWidget);
      expect(live(bed, 'Alpha Gym').currentOccupancy, 20);

      await tester.enterText(find.byType(TextField).last, '30');
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      expect(live(bed, 'Alpha Gym').currentOccupancy, 50);
      expect(bed.writes.last, 'adjustOccupancy 101 30');
    });

    testWidgets('bulk remove is checked against who is inside',
        (tester) async {
      final bed = await pumpAdmin(tester);
      await tester.tap(inCard('Alpha Gym', find.text('Add or remove many')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).last, '25');
      await tester.tap(find.widgetWithText(OutlinedButton, 'Remove'));
      await tester.pump();
      expect(find.text('Only 20 people are recorded here.'), findsOneWidget);

      await tester.enterText(find.byType(TextField).last, '5');
      await tester.tap(find.widgetWithText(OutlinedButton, 'Remove'));
      await tester.pumpAndSettle();
      expect(live(bed, 'Alpha Gym').currentOccupancy, 15);
    });

    testWidgets('an empty or zero number is refused with a message',
        (tester) async {
      await pumpAdmin(tester);
      await tester.tap(inCard('Alpha Gym', find.text('Add or remove many')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pump();
      expect(find.text('Enter a number of people, 1 or more.'), findsOneWidget);
    });

    testWidgets('the count field accepts digits only', (tester) async {
      await pumpAdmin(tester);
      await tester.tap(inCard('Alpha Gym', find.text('Add or remove many')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '1a2-3');
      expect(
        tester.widget<TextField>(find.byType(TextField).last).controller!.text,
        '123',
      );
    });
  });

  group('when saving fails, nothing changes and the officer is told why', () {
    testWidgets('offline: a clear message, and nothing is changed or pulled',
        (tester) async {
      final bed = await pumpAdmin(tester);
      final pullsBefore = bed.pulls;
      bed.backend.offline = true;
      await tester.tap(find.byTooltip('Add 1 person to Alpha Gym'));
      await settle(tester);

      expect(
          find.text("You're offline. Changes can't be saved until you're "
              'connected.'),
          findsOneWidget);
      expect(find.text('Added 1 person to Alpha Gym'), findsNothing);
      expect(live(bed, 'Alpha Gym').currentOccupancy, 20);
      expect(bed.centerRepo.centers.first.currentOccupancy, 20,
          reason: 'not even the stored copy was touched');
      expect(bed.pulls, pullsBefore);
    });

    testWidgets('offline status change: same message, status unchanged',
        (tester) async {
      final bed = await pumpAdmin(tester);
      bed.backend.offline = true;
      await tester.tap(statusChip('Alpha Gym', 'Full'));
      await settle(tester);

      expect(find.textContaining("You're offline"), findsOneWidget);
      expect(live(bed, 'Alpha Gym').currentStatus, CenterStatus.open);
    });

    testWidgets('a refusal from the server is shown, not hidden',
        (tester) async {
      final bed = await pumpAdmin(tester);
      bed.backend.failWith = const AdminServerFailure('Not an admin');
      await tester.tap(find.byTooltip('Add 1 person to Alpha Gym'));
      await settle(tester);

      expect(find.text('That change was not saved: Not an admin'),
          findsOneWidget);
      expect(live(bed, 'Alpha Gym').currentOccupancy, 20);
    });

    testWidgets('an ended session says to sign in again', (tester) async {
      final bed = await pumpAdmin(tester);
      bed.backend.failWith = const AdminSessionFailure();
      await tester.tap(find.byTooltip('Add 1 person to Alpha Gym'));
      await settle(tester);

      expect(find.textContaining('Your sign-in has expired'), findsOneWidget);
      expect(live(bed, 'Alpha Gym').currentOccupancy, 20);
    });

    testWidgets('an undo that cannot reach the server says so too',
        (tester) async {
      final bed = await pumpAdmin(tester);
      await tester.tap(find.byTooltip('Add 1 person to Alpha Gym'));
      await settle(tester);
      expect(live(bed, 'Alpha Gym').currentOccupancy, 21);

      bed.backend.offline = true;
      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(find.textContaining("You're offline"), findsOneWidget);
      expect(live(bed, 'Alpha Gym').currentOccupancy, 21);
    });

    testWidgets('the server clamps a stale request and its answer is what '
        'shows', (tester) async {
      final bed = await pumpAdmin(tester);
      // Someone else already put 95 people in: this phone still shows 20.
      bed.backend.serverCenters[101] =
          (status: 'open', occupancy: 95, max: 100);
      await tester.tap(inCard('Alpha Gym', find.text('Add or remove many')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '30');
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();

      expect(live(bed, 'Alpha Gym').currentOccupancy, 100);
      expect(live(bed, 'Alpha Gym').currentStatus, CenterStatus.full);
      expect(find.text('Added 5 people to Alpha Gym'), findsOneWidget);
    });
  });

  group('the shelter filter reaches every admin surface', () {
    List<EvacuationCenter> withNonShelters() => [
          _center(1, 'Alpha Gym', occupancy: 20),
          _center(2, 'Saint Julian Academy', occupancy: 40, isShelter: false),
          _center(3, 'Janiuay Plaza', isShelter: false),
          _center(4, 'Janiuay Pilot Elementary School', isShelter: false),
          _center(5, 'Bravo School', occupancy: 10),
        ];

    testWidgets('Overview lists and counts only shelters', (tester) async {
      await pumpAdmin(tester, centers: withNonShelters());
      await tester.pump(const Duration(seconds: 1)); // numbers count up

      expect(find.text('Alpha Gym'), findsOneWidget);
      expect(find.text('Bravo School'), findsOneWidget);
      expect(find.text('Saint Julian Academy'), findsNothing);
      expect(find.text('Janiuay Plaza'), findsNothing);
      expect(find.text('Janiuay Pilot Elementary School'), findsNothing);
      expect(find.text('2 in total'), findsOneWidget);
      expect(find.text('30'), findsOneWidget); // 20 + 10, not 70
      expect(find.text('of 200 places'), findsOneWidget);
      expect(find.text('of 2'), findsOneWidget); // centers open
    });

    testWidgets('search cannot find a non-shelter', (tester) async {
      await pumpAdmin(tester, centers: withNonShelters());
      await tester.enterText(
          find.widgetWithText(TextField, 'Search centers'), 'plaza');
      await tester.pump();
      expect(find.textContaining('No center matches'), findsOneWidget);
      expect(find.text('Janiuay Plaza'), findsNothing);
    });

    testWidgets('a dashboard with only non-shelters shows the empty state',
        (tester) async {
      await pumpAdmin(tester, centers: [
        _center(2, 'Saint Julian Academy', isShelter: false),
      ]);
      expect(find.text('No evacuation centers'), findsOneWidget);
      expect(find.text('Saint Julian Academy'), findsNothing);
    });

    test('writes refuse a non-shelter, whatever the caller passes', () async {
      final bed = AdminBed(withNonShelters());
      await bed.db.loadEvacuationCenters();
      for (final result in [
        await bed.db.updateCenterStatus(2, CenterStatus.closed),
        await bed.db.addPeopleToCenter(2, 1),
        await bed.db.removePeopleFromCenter(2, 1),
      ]) {
        expect(result.ok, isFalse);
        expect(result.message, AdminMessages.notAShelter);
      }
      expect(bed.writes, isEmpty, reason: 'nothing reached the server');
      expect(
          bed.db.allCenters.firstWhere((c) => c.centerId == 2).currentOccupancy,
          40);
    });

    test('a shelter that stops being one on the server drops out', () async {
      final bed = AdminBed(withNonShelters());
      await bed.db.loadEvacuationCenters();
      expect(bed.db.evacuationCenters.map((c) => c.centerName),
          ['Alpha Gym', 'Bravo School']);
      // The next sync flips the flag.
      bed.centerRepo.centers[0] =
          bed.centerRepo.centers[0].copyWith(isShelter: false);
      await bed.db.loadEvacuationCenters();
      expect(
          bed.db.evacuationCenters.map((c) => c.centerName), ['Bravo School']);
      expect((await bed.db.addPeopleToCenter(1, 1)).ok, isFalse);
    });
  });

  group("the same area rule as Home: shelters inside Poblacion only", () {
    // The seeded set: 14 centers, 3 not shelters, 11 shelters of which 5 are
    // inside the covered area (Home shows these 5) and 6 are in other barangays.
    const inside = LatLng(10.9450, 122.5028);
    const outside = LatLng(10.9810, 122.4816);
    List<EvacuationCenter> seeded() => [
          for (var i = 1; i <= 5; i++)
            _center(i, 'Town Shelter $i', occupancy: i * 10),
          for (var i = 6; i <= 11; i++)
            _center(i, 'Barangay Shelter $i', occupancy: 7),
          _center(12, 'Saint Julian Academy', occupancy: 99, isShelter: false),
          _center(13, 'Janiuay Plaza', occupancy: 99, isShelter: false),
          _center(14, 'Janiuay Pilot Elementary School',
              occupancy: 99, isShelter: false),
        ];
    final spots = {
      for (var i = 1; i <= 14; i++) i: (i >= 6 && i <= 11) ? outside : inside,
    };

    testWidgets('Overview lists and counts the 5 residents see, not all 11',
        (tester) async {
      final bed = await pumpAdmin(tester, centers: seeded(), positions: spots);
      await tester.pump(const Duration(seconds: 1)); // numbers count up

      expect(bed.db.evacuationCenters, hasLength(11),
          reason: 'the 11 shelters are stored');
      for (var i = 1; i <= 5; i++) {
        expect(find.text('Town Shelter $i'), findsOneWidget);
      }
      for (var i = 6; i <= 11; i++) {
        expect(find.text('Barangay Shelter $i'), findsNothing);
      }
      expect(find.text('Saint Julian Academy'), findsNothing);

      expect(find.text('5 in total'), findsOneWidget);
      expect(find.text('of 5'), findsOneWidget); // centers open
      expect(find.text('150'), findsOneWidget); // 10+20+30+40+50, not +42
      expect(find.text('of 500 places'), findsOneWidget); // 5 x 100, not 1100
      expect(bed.db.getTotalCurrentOccupancy(), 150);
      expect(bed.db.getTotalMaxCapacity(), 500);
      expect(bed.db.getCenterStats()['total'], 5);
    });

    testWidgets('the area notice says how many are left out', (tester) async {
      await pumpAdmin(tester, centers: seeded(), positions: spots);
      expect(find.byType(AreaNotice), findsOneWidget);
      expect(find.textContaining('6 more centers in other barangays'),
          findsOneWidget);
    });

    testWidgets('search cannot reach a center outside the area',
        (tester) async {
      await pumpAdmin(tester, centers: seeded(), positions: spots);
      await tester.enterText(
          find.widgetWithText(TextField, 'Search centers'), 'barangay');
      await tester.pump();
      expect(find.textContaining('No center matches'), findsOneWidget);
    });

    testWidgets('no notice when nothing is left out', (tester) async {
      await pumpAdmin(tester);
      expect(find.textContaining('other barangays'), findsNothing);
    });
  });

  group('the header', () {
    testWidgets("shows the officer's name and role", (tester) async {
      await pumpAdmin(tester);
      expect(find.text('MDRRMO admin'), findsOneWidget);
      expect(find.text('Test Officer · Operator'), findsOneWidget);
    });

    testWidgets('a commander is labelled as one', (tester) async {
      final bed = AdminBed(_fixture());
      bed.backend.profiles[bed.db.currentAdminId!] = const AdminProfile(
          id: '11111111-1111-4111-8111-111111111111',
          name: 'Chief Reyes',
          role: 'commander');
      await pumpAdmin(tester, bed: bed);
      // The dashboard re-reads the profile when it opens.
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Chief Reyes · Commander'), findsOneWidget);
    });

    testWidgets('lays out at 200% text without overflow', (tester) async {
      await pumpAdmin(tester, textScale: 2.0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a dashboard opened without a session goes to sign-in',
        (tester) async {
      final bed = await pumpAdmin(tester, signedIn: false);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('MDRRMO staff'), findsOneWidget);
      expect(bed.db.isLoggedIn, isFalse);
    });

    testWidgets('the server removing the profile signs the officer out',
        (tester) async {
      final bed = await pumpAdmin(tester);
      bed.backend.profiles.clear();
      await bed.db.refreshProfile();
      await tester.pumpAndSettle();
      expect(bed.db.isLoggedIn, isFalse);
      expect(find.text('MDRRMO staff'), findsOneWidget);
      expect(bed.backend.signOuts, 1);
    });
  });

  group('Active closures (the Roads tab)', () {
    /// Closures as a sync leaves them: rows keyed by segment, restored into
    /// the provider the way the app does at start.
    Future<RoadStatusProvider> roadsWithClosures() async {
      final now = DateTime.now();
      final repo = FakeRoadStatusRepo()
        ..rows['a|b'] = RoadStatusRecord(
          roadId: 'a|b',
          roadName: 'San Pedro Street',
          status: 'flooded',
          reason: 'River overflow',
          updatedAt: now.subtract(const Duration(minutes: 5)),
        )
        ..rows['c|d'] = RoadStatusRecord(
          roadId: 'c|d',
          status: 'blocked',
          updatedAt: now.subtract(const Duration(hours: 2)),
        );
      final roads = RoadStatusProvider(repository: repo);
      await roads.loadPersistedStatuses(const [], edgeIndex: {
        'a|b': testEdge('a', 'b'),
        'c|d': testEdge('c', 'd'),
      });
      return roads;
    }

    testWidgets('says so when nothing is closed', (tester) async {
      await pumpAdmin(tester);
      await openTab(tester, 'Roads');
      expect(find.text('Active closures'), findsOneWidget);
      expect(find.text('No active closures'), findsOneWidget);
      expect(find.text('Every road is open.'), findsOneWidget);
    });

    testWidgets('lists each closure: name or "Unnamed road", icon and label, '
        'reason and updated time', (tester) async {
      await pumpAdmin(tester, roads: await roadsWithClosures());
      await openTab(tester, 'Roads');

      expect(find.text('No active closures'), findsNothing);
      expect(find.text('San Pedro Street'), findsOneWidget);
      expect(find.text('River overflow'), findsOneWidget);
      expect(find.text('Updated 5 min ago'), findsOneWidget);
      expect(find.text('Unnamed road'), findsOneWidget);

      // The status is a label with an icon, never color alone.
      final flooded = find.widgetWithText(StatusChip, 'Flooded');
      final blocked = find.widgetWithText(StatusChip, 'Blocked');
      expect(flooded, findsOneWidget);
      expect(blocked, findsOneWidget);
      expect(find.descendant(of: flooded, matching: find.byType(Icon)),
          findsOneWidget);
      expect(find.descendant(of: blocked, matching: find.byType(Icon)),
          findsOneWidget);

      // Newest first.
      expect(tester.getTopLeft(find.text('San Pedro Street')).dy,
          lessThan(tester.getTopLeft(find.text('Unnamed road')).dy));
    });

    testWidgets('summarizes how many closures are in each state',
        (tester) async {
      await pumpAdmin(tester, roads: await roadsWithClosures());
      await openTab(tester, 'Roads');
      expect(find.text('1 blocked'), findsOneWidget);
      expect(find.text('1 flooded'), findsOneWidget);
    });

    testWidgets('is read-only: no control on the tab can change a status',
        (tester) async {
      await pumpAdmin(tester);
      await openTab(tester, 'Roads');
      // IndexedStack keeps every tab mounted, so scope to this tab: the
      // other tabs (center status, log filters) still use ChoiceChip.
      expect(
        find.descendant(
            of: find.byType(AdminRoadsTab), matching: find.byType(ChoiceChip)),
        findsNothing,
      );
    });
  });

  group('Log', () {
    LogEntry row(
      int id,
      String action, {
      String? from,
      String? to,
      String target = '101',
      String type = 'center',
      String? admin = 'Chief Reyes',
      DateTime? at,
    }) =>
        LogEntry(
          updateId: id,
          timestamp: at ?? DateTime.now().subtract(Duration(minutes: id)),
          targetType: type,
          targetId: target,
          action: action,
          adminName: admin,
          oldValue: from,
          newValue: to,
        );

    testWidgets('reads as sentences with centers and officers named, not codes',
        (tester) async {
      final bed = AdminBed(_fixture());
      bed.backend.log = [
        row(1, 'CENTER_OCCUPANCY_CHANGED', from: '20', to: '21'),
        row(2, 'CENTER_STATUS_CHANGED', from: 'open', to: 'full'),
        row(3, 'SEGMENT_STATUS_CHANGED',
            from: 'open',
            to: 'flooded',
            type: 'road',
            target: 'a|b',
            admin: 'Test Officer'),
      ];
      await pumpAdmin(tester, bed: bed);
      await openTab(tester, 'Log');

      expect(find.text('Added 1 person to Alpha Gym (now 21)'), findsOneWidget);
      expect(find.text('Set Alpha Gym to Full'), findsOneWidget);
      expect(find.text('Marked a road segment as flooded'), findsOneWidget);
      expect(find.textContaining('CENTER_STATUS_CHANGED'), findsNothing);
      expect(find.textContaining('Chief Reyes'), findsWidgets);
      expect(find.textContaining('Test Officer'), findsWidgets);
      expect(bed.backend.calls, contains('fetchLog 100'),
          reason: 'the latest 100 rows are asked for');
    });

    testWidgets('a change made on the phone shows up in the log it reads back',
        (tester) async {
      final bed = await pumpAdmin(tester);
      await tester.tap(find.byTooltip('Add 1 person to Alpha Gym'));
      await settle(tester);
      await openTab(tester, 'Log');
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Added 1 person to Alpha Gym (now 21)'), findsOneWidget);
      // No audit row was written on the phone: only the server has one.
      expect(bed.backend.log, hasLength(1));
    });

    testWidgets('a row about a center that is no longer a shelter keeps its '
        'name', (tester) async {
      final bed = AdminBed([
        _center(1, 'Alpha Gym'),
        _center(2, 'Saint Julian Academy', isShelter: false),
      ]);
      bed.backend.log = [
        row(1, 'CENTER_STATUS_CHANGED', from: 'open', to: 'closed', target: '102'),
      ];
      await pumpAdmin(tester, bed: bed);
      await openTab(tester, 'Log');
      expect(find.text('Set Saint Julian Academy to Closed'), findsOneWidget);
    });

    testWidgets('a code the app does not know is shown readably, not hidden',
        (tester) async {
      final bed = AdminBed(_fixture());
      bed.backend.log = [
        row(1, 'SIREN_TEST_RUN',
            from: 'idle', to: 'sounded', type: 'account', target: 'x'),
      ];
      await pumpAdmin(tester, bed: bed);
      await openTab(tester, 'Log');
      expect(find.text('Siren test run (idle → sounded)'), findsOneWidget);
    });

    testWidgets('filters by kind and offers a way back', (tester) async {
      final bed = AdminBed(_fixture());
      bed.backend.log = [
        row(1, 'CENTER_OCCUPANCY_CHANGED', from: '20', to: '21'),
      ];
      await pumpAdmin(tester, bed: bed);
      await openTab(tester, 'Log');

      const text = 'Added 1 person to Alpha Gym (now 21)';
      expect(find.text(text), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Roads'));
      await tester.pump();
      expect(find.text('Nothing under Roads'), findsOneWidget);
      expect(find.text(text), findsNothing);

      await tester.tap(find.text('Show all'));
      await tester.pump();
      expect(find.text(text), findsOneWidget);
    });

    testWidgets('is honest when nothing has been recorded', (tester) async {
      await pumpAdmin(tester);
      await openTab(tester, 'Log');
      expect(find.text('Nothing recorded yet'), findsOneWidget);
    });

    testWidgets('offline, it shows the last saved copy and says so',
        (tester) async {
      // A first, online read saves the log...
      final first = AdminBed(_fixture(), signedIn: false);
      first.backend.log = [
        row(1, 'CENTER_OCCUPANCY_CHANGED', from: '20', to: '21'),
      ];
      expect(
          (await first.db.login('officer@example.test', 'secret-pass')).ok,
          isTrue);
      await first.db.loadLog();
      expect(first.db.logFromCache, isFalse);

      // ...which a restarted, offline phone still shows.
      final restarted = AdminBed(_fixture(), signedIn: false);
      restarted.backend.offline = true;
      restarted.backend.restoredUserId = restarted.backend.userIds.values.first;
      await restarted.db.initialize();
      expect(restarted.db.isLoggedIn, isTrue);

      await pumpAdmin(tester, bed: restarted);
      await openTab(tester, 'Log');
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Added 1 person to Alpha Gym (now 21)'), findsOneWidget);
      expect(find.textContaining("You're offline. Showing the log as last saved"),
          findsOneWidget);
      expect(find.textContaining('Last updated'), findsOneWidget);
    });

    testWidgets('offline with nothing saved yet says so', (tester) async {
      final bed = AdminBed(_fixture());
      bed.backend.offline = true;
      await pumpAdmin(tester, bed: bed);
      await openTab(tester, 'Log');
      expect(find.text('The log could not be loaded'), findsOneWidget);
    });
  });

  group('sign in and out', () {
    Future<void> fill(WidgetTester tester, String email, String password) async {
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Email'), email);
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Password'), password);
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('the form checks for empty fields', (tester) async {
      await pumpAdmin(tester,
          signedIn: false, home: const AdminLoginScreen());
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pump();
      expect(find.text('Enter your email'), findsOneWidget);
      expect(find.text('Enter your password'), findsOneWidget);
    });

    testWidgets('a wrong password says so plainly', (tester) async {
      final bed = await pumpAdmin(tester,
          signedIn: false, home: const AdminLoginScreen());
      await fill(tester, 'officer@example.test', 'nope');
      expect(find.text('That email or password is not right.'), findsOneWidget);
      expect(find.text('MDRRMO admin'), findsNothing);
      expect(bed.backend.profileReads, 0);
    });

    testWidgets('the right password opens the dashboard with name and role',
        (tester) async {
      await pumpAdmin(tester,
          signedIn: false, home: const AdminLoginScreen());
      await fill(tester, 'officer@example.test', 'secret-pass');
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('MDRRMO admin'), findsOneWidget);
      expect(find.text('Test Officer · Operator'), findsOneWidget);
    });

    testWidgets('an account with no admin profile is refused and signed out',
        (tester) async {
      final bed = await pumpAdmin(tester,
          signedIn: false, home: const AdminLoginScreen());
      bed.backend.addAccount('visitor@example.test', 'pw',
          id: '22222222-2222-4222-8222-222222222222', profile: false);
      await fill(tester, 'visitor@example.test', 'pw');

      expect(find.text('No admin profile for this account'), findsOneWidget);
      expect(find.text('MDRRMO admin'), findsNothing);
      expect(bed.db.isLoggedIn, isFalse);
      expect(bed.backend.signOuts, 1, reason: 'the session is ended again');
      expect(bed.backend.restoredUserId, isNull);
    });

    testWidgets('offline, it says so and does not sign in', (tester) async {
      final bed = await pumpAdmin(tester,
          signedIn: false, home: const AdminLoginScreen());
      bed.backend.offline = true;
      await fill(tester, 'officer@example.test', 'secret-pass');
      expect(find.textContaining("You're offline"), findsOneWidget);
      expect(bed.db.isLoggedIn, isFalse);
    });

    testWidgets('a technical failure is not shown as a stack of text',
        (tester) async {
      final bed = await pumpAdmin(tester,
          signedIn: false, home: const AdminLoginScreen());
      bed.backend.failWith = const AdminServerFailure('500 Exception: boom');
      await fill(tester, 'officer@example.test', 'secret-pass');
      expect(find.text('Could not sign in. Please try again.'), findsOneWidget);
      expect(find.textContaining('boom'), findsNothing);
    });

    testWidgets('a saved session skips the form', (tester) async {
      await pumpAdmin(tester, home: const AdminLoginScreen());
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('MDRRMO admin'), findsOneWidget);
    });

    testWidgets('the password can be shown, and no starter account is named',
        (tester) async {
      await pumpAdmin(tester,
          signedIn: false, home: const AdminLoginScreen());
      await tester.tap(find.byTooltip('Show password'));
      await tester.pump();
      expect(find.byTooltip('Hide password'), findsOneWidget);
      expect(find.textContaining('admin123'), findsNothing);
      expect(find.textContaining('starter account'), findsNothing);
    });

    testWidgets('signing out asks first, then returns to the sign-in form',
        (tester) async {
      final bed = await pumpAdmin(tester);
      await tester.tap(find.byTooltip('Sign out'));
      await tester.pumpAndSettle();
      expect(find.text('Sign out?'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(bed.db.isLoggedIn, isTrue);

      await tester.tap(find.byTooltip('Sign out'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
      await tester.pumpAndSettle();
      expect(bed.db.isLoggedIn, isFalse);
      expect(bed.backend.signOuts, 1);
      expect(find.text('MDRRMO staff'), findsOneWidget);
    });

    testWidgets('the form lays out at 200% text without overflow',
        (tester) async {
      await pumpAdmin(tester,
          signedIn: false,
          textScale: 2.0,
          home: const AdminLoginScreen());
      expect(tester.takeException(), isNull);
    });
  });
}
