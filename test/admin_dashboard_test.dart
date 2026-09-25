import 'package:evacuation_app/data/models/evacuation_center.dart';
import 'package:evacuation_app/presentation/screens/admin/admin_roads_tab.dart';
import 'package:evacuation_app/presentation/screens/admin_dashboard_screen.dart';
import 'package:evacuation_app/presentation/screens/admin_login_screen.dart';
import 'package:evacuation_app/presentation/state/road_status_provider.dart';
import 'package:evacuation_app/presentation/theme/app_theme.dart';
import 'package:evacuation_app/presentation/widgets/app_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
}) =>
    center(id, name, capacity: capacity, occupancy: occupancy, status: status);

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
}) async {
  tester.view.physicalSize = const Size(360, 2400) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  final bed = AdminBed(centers ?? _fixture(), signedIn: signedIn);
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
      expect(bed.auditRepo.actions, ['UPDATE_STATUS: Full']);
      expect(find.text('Alpha Gym is now Full'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(live(bed, 'Alpha Gym').currentStatus, CenterStatus.open);
      expect(bed.auditRepo.actions.last, 'UPDATE_STATUS: Open');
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
      expect(bed.auditRepo.actions, isEmpty);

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
      expect(bed.auditRepo.actions, ['ADD_PEOPLE: +1 (total: 21)']);
      expect(find.text('Added 1 person to Alpha Gym'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(live(bed, 'Alpha Gym').currentOccupancy, 20);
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
      expect(
          bed.auditRepo.actions, contains(startsWith('AUTO_STATUS: Full')));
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
      expect(bed.auditRepo.actions.last, 'ADD_PEOPLE: +30 (total: 50)');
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

  group('when saving fails', () {
    testWidgets('a database error is shown, not hidden', (tester) async {
      final bed = await pumpAdmin(tester);
      bed.centerRepo.failWrites = true;
      await tester.tap(find.byTooltip('Add 1 person to Alpha Gym'));
      await settle(tester);

      expect(find.textContaining('That was not saved'), findsOneWidget);
      expect(find.text('Added 1 person to Alpha Gym'), findsNothing);
    });

    testWidgets('a signed-out admin cannot change anything', (tester) async {
      final bed = await pumpAdmin(tester, signedIn: false);
      await tester.tap(find.byTooltip('Add 1 person to Alpha Gym'));
      await settle(tester);

      expect(find.textContaining('That was not saved'), findsOneWidget);
      expect(live(bed, 'Alpha Gym').currentOccupancy, 20);
      expect(bed.auditRepo.actions, isEmpty);
    });
  });

  group('Roads', () {
    testWidgets('search finds a road by name', (tester) async {
      await pumpAdmin(tester);
      await openTab(tester, 'Roads');
      await tester.enterText(
          find.widgetWithText(TextField, 'Search roads'), 'zzzzqqq');
      await tester.pump();
      expect(find.textContaining('No road matches'), findsOneWidget);
    });

    testWidgets('summarizes how many roads are in each state',
        (tester) async {
      await pumpAdmin(tester);
      await openTab(tester, 'Roads');
      expect(find.textContaining(' blocked'), findsWidgets);
      expect(find.textContaining(' flooded'), findsWidgets);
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
    testWidgets('reads as sentences with names, not codes', (tester) async {
      final bed = await pumpAdmin(tester);
      await tester.tap(find.byTooltip('Add 1 person to Alpha Gym'));
      await settle(tester);
      await tester.tap(statusChip('Alpha Gym', 'Full'));
      await settle(tester);

      await openTab(tester, 'Log');
      expect(find.text('Added 1 person to Alpha Gym (now 21)'), findsOneWidget);
      expect(find.text('Set Alpha Gym to Full'), findsOneWidget);
      expect(find.textContaining('UPDATE_STATUS'), findsNothing);
      expect(find.textContaining('admin 1'), findsWidgets);
      expect(bed.auditRepo.actions, hasLength(2));
    });

    testWidgets('filters by kind and offers a way back', (tester) async {
      await pumpAdmin(tester);
      await tester.tap(find.byTooltip('Add 1 person to Alpha Gym'));
      await settle(tester);
      await openTab(tester, 'Log');

      const row = 'Added 1 person to Alpha Gym (now 21)';
      expect(find.text(row), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Roads'));
      await tester.pump();
      expect(find.text('Nothing under Roads'), findsOneWidget);
      expect(find.text(row), findsNothing);

      await tester.tap(find.text('Show all'));
      await tester.pump();
      expect(find.text(row), findsOneWidget);
    });

    testWidgets('is honest when nothing has been recorded', (tester) async {
      await pumpAdmin(tester);
      await openTab(tester, 'Log');
      expect(find.text('Nothing recorded yet'), findsOneWidget);
    });
  });

  group('sign in and out', () {
    testWidgets('the form checks for empty fields', (tester) async {
      await pumpAdmin(tester,
          signedIn: false, home: const AdminLoginScreen());
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pump();
      expect(find.text('Enter your username'), findsOneWidget);
      expect(find.text('Enter your password'), findsOneWidget);
    });

    testWidgets('a wrong password says so plainly', (tester) async {
      await pumpAdmin(tester,
          signedIn: false, home: const AdminLoginScreen());
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Username'), 'admin');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Password'), 'nope');
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('That username or password is not right.'),
          findsOneWidget);
      expect(find.text('MDRRMO admin'), findsNothing);
    });

    testWidgets('the right password opens the dashboard', (tester) async {
      await pumpAdmin(tester,
          signedIn: false, home: const AdminLoginScreen());
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Username'), 'admin');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Password'), 'admin123');
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('MDRRMO admin'), findsOneWidget);
    });

    testWidgets('a saved session skips the form', (tester) async {
      await pumpAdmin(tester, home: const AdminLoginScreen());
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('MDRRMO admin'), findsOneWidget);
    });

    testWidgets('a technical failure is not shown as a stack of text',
        (tester) async {
      final bed = await pumpAdmin(tester,
          signedIn: false, home: const AdminLoginScreen());
      bed.adminRepo.passwords.clear();
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Username'), 'admin');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Password'), 'x');
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Exception'), findsNothing);
    });

    testWidgets('the password can be shown, and the default is not printed',
        (tester) async {
      await pumpAdmin(tester,
          signedIn: false, home: const AdminLoginScreen());
      await tester.tap(find.byTooltip('Show password'));
      await tester.pump();
      expect(find.byTooltip('Hide password'), findsOneWidget);
      // Never a hint in the form itself; only the debug-build note exists.
      expect(find.textContaining('Default:'), findsNothing);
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
