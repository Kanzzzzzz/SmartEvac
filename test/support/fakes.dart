// Shared fakes and helpers for widget tests that need providers, a location
// source and a phone-sized window.
import 'dart:async';

import 'package:evacuation_app/data/models/evacuation_center.dart';
import 'package:evacuation_app/domain/services/launcher_service.dart';
import 'package:evacuation_app/domain/services/location_service.dart';
import 'package:evacuation_app/presentation/state/content_provider.dart';
import 'package:evacuation_app/presentation/state/database_provider.dart';
import 'package:evacuation_app/presentation/state/geojson_provider.dart';
import 'package:evacuation_app/presentation/state/preparedness_provider.dart';
import 'package:evacuation_app/presentation/state/road_status_provider.dart';
import 'package:evacuation_app/presentation/state/settings_provider.dart';
import 'package:evacuation_app/presentation/state/shell_controller.dart';
import 'package:evacuation_app/presentation/state/user_location_provider.dart';
import 'package:evacuation_app/presentation/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

class FakeLocationSource implements LocationSource {
  FakeLocationSource({
    this.status = LocationStatus.ready,
    this.position = const LatLng(10.9450, 122.5028),
    this.grantOnRequest = true,
  });

  LocationStatus status;
  LatLng? position;
  bool grantOnRequest;
  int requests = 0;

  /// Push readings here to simulate the user walking.
  final StreamController<LocationFix> fixes =
      StreamController<LocationFix>.broadcast();

  @override
  Stream<LocationFix> updates() => fixes.stream;

  @override
  Future<LocationStatus> check({required bool requestPermission}) async {
    if (requestPermission && status == LocationStatus.permissionDenied) {
      requests++;
      if (grantOnRequest) status = LocationStatus.ready;
    }
    return status;
  }

  @override
  Future<LatLng?> currentPosition() async => position;

  @override
  Future<void> openSettings() async {}

  @override
  Future<void> openLocationSettings() async {}
}

EvacuationCenter center(
  int node,
  String name, {
  int occupancy = 10,
  int capacity = 100,
  String status = CenterStatus.open,
}) =>
    EvacuationCenter(
      centerId: node,
      nodeId: node,
      centerName: name,
      maxCapacity: capacity,
      currentOccupancy: occupancy,
      currentStatus: status,
    );

// Inside the Poblacion box (see AreaConfig), measured from the fake user at
// 10.9450, 122.5028. A center outside the covered area is filtered out of
// every screen, so fixtures have to sit inside it.
final positions = <int, LatLng>{
  1: const LatLng(10.9550, 122.5028), // ~1.1 km from the fake user
  2: const LatLng(10.9500, 122.5028), // ~0.55 km
  3: const LatLng(10.9600, 122.5028), // ~1.7 km
  4: const LatLng(10.9460, 122.5028), // very near, but not open
};

Future<GeoJsonProvider> loadGeo(WidgetTester tester) async {
  late final GeoJsonProvider geo;
  await tester.runAsync(() async {
    geo = GeoJsonProvider();
    while (geo.isLoading) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  });
  return geo;
}

/// Records what the app tried to open (a call, a text message).
class FakeLauncher implements Launcher {
  final List<Uri> opened = [];

  /// What [open] reports: false simulates a phone with no dialer.
  bool succeed = true;

  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return succeed;
  }
}

Future<ContentProvider> loadContent(WidgetTester tester) async {
  late final ContentProvider content;
  await tester.runAsync(() async {
    content = ContentProvider();
    while (content.isLoading) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  });
  return content;
}

/// The providers a screen test can inspect after the run.
class TestBed {
  TestBed({
    required this.content,
    required this.prep,
    required this.launcher,
    required this.settings,
  });

  final ContentProvider content;
  final PreparednessProvider prep;
  final FakeLauncher launcher;
  final SettingsProvider settings;
}

Future<TestBed> pumpScreen(
  WidgetTester tester, {
  required Widget screen,
  required DatabaseProvider db,
  required GeoJsonProvider geo,
  required UserLocationProvider location,
  required ShellController shell,
  double textScale = 1.0,
  // Tall by default so a lazily-built list has every card on screen.
  Size size = const Size(360, 1800),
  ContentProvider? content,
  PreparednessProvider? prep,
  FakeLauncher? launcher,
  SettingsProvider? settings,
  RoadStatusProvider? roads,

  /// True shows [screen] as the whole app (its own Scaffold and navigation);
  /// false wraps it in a Scaffold like a tab.
  bool bare = false,
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  final bed = TestBed(
    content: content ?? await loadContent(tester),
    prep: prep ?? PreparednessProvider(),
    launcher: launcher ?? FakeLauncher(),
    settings: settings ?? SettingsProvider(),
  );

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: db),
        ChangeNotifierProvider.value(value: geo),
        ChangeNotifierProvider.value(value: location),
        ChangeNotifierProvider.value(value: shell),
        ChangeNotifierProvider.value(value: roads ?? RoadStatusProvider()),
        ChangeNotifierProvider.value(value: bed.content),
        ChangeNotifierProvider.value(value: bed.prep),
        ChangeNotifierProvider.value(value: bed.settings),
        Provider<Launcher>.value(value: bed.launcher),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: bare ? screen : Scaffold(body: screen),
      ),
    ),
  );
  await tester.pump(); // post-frame location refresh
  await tester.pump(const Duration(milliseconds: 400));
  return bed;
}

DatabaseProvider dbWith(List<EvacuationCenter> centers) {
  final db = DatabaseProvider();
  db.debugSetCenters(centers, positions: positions);
  return db;
}
