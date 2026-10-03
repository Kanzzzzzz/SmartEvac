import 'package:evacuation_app/data/content/alert_status.dart';
import 'package:evacuation_app/data/models/evacuation_center.dart';
import 'package:evacuation_app/data/models/road_edge.dart';
import 'package:evacuation_app/data/sync/remote_models.dart';
import 'package:evacuation_app/data/sync/sync_service.dart';
import 'package:evacuation_app/presentation/state/database_provider.dart';
import 'package:evacuation_app/presentation/state/geojson_provider.dart';
import 'package:evacuation_app/presentation/state/road_status_provider.dart';
import 'package:evacuation_app/presentation/state/sync_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/sync_fakes.dart';

/// The whole phone side of a sync, on real SQLite and the real road network:
/// a scripted server in, what the screens read out.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTempDatabase();

  late GeoJsonProvider geo;
  late String segmentKey;
  var clock = DateTime.utc(2026, 10, 2, 8, 0);

  setUpAll(() async {
    geo = GeoJsonProvider();
    while (geo.isLoading) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    final edge = geo.geoService.edges.first;
    segmentKey = roadPairKey(edge.start.id, edge.end.id);
  });

  late DatabaseProvider db;
  late RoadStatusProvider roads;
  late FakeRemote remote;
  late SyncProvider sync;

  SyncProvider newSync({bool withService = true}) => SyncProvider(
        db: db,
        roads: roads,
        geo: geo,
        service: withService
            ? SyncService(remote: remote, clock: () => clock)
            : null,
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    clock = DateTime.utc(2026, 10, 2, 8, 0);
    db = DatabaseProvider();
    await db.syncEvacuationCentersFromLandmarks(); // 14, as a new install
    roads = RoadStatusProvider();
    remote = FakeRemote(version: 9)
      ..centers = [
        centerRow(3, 'Janiuay Plaza Dome', status: 'full', occupancy: 100),
        centerRow(2, 'Saint Julian Academy', isShelter: false),
      ]
      ..segments = [segmentRow(segmentKey, name: 'Test Road', reason: 'Fallen tree')]
      ..disaster = disasterRow('typhoon', 'warning', message: 'Signal No. 2')
      ..incidents = [incidentRow(7, note: 'Smoke near the market')];
    sync = newSync();
  });

  tearDown(() async {
    // Undo the closures so the shared road graph is clean for the next test.
    for (final e in geo.geoService.edges) {
      e.isAccessible = true;
      e.reverse?.isAccessible = true;
    }
  });

  test('before any sync the banner does not claim that all is well', () {
    expect(sync.alert.headline, alertNotYetSynced().headline);
    expect(sync.alert.updatedAt, isNull);
    expect(sync.incidents, isEmpty);
    expect(sync.lastSyncedAt, isNull);
  });

  test('a pull updates the centers, roads, banner and fire markers', () async {
    final revisionBefore = roads.revision;

    await sync.sync();

    expect(sync.lastResult!.outcome, SyncOutcome.updated);

    // Centers: from the server, and a non-shelter drops out of what residents see.
    final dome = db.evacuationCenters
        .firstWhere((c) => c.centerName == 'Janiuay Plaza Dome');
    expect(dome.currentStatus, CenterStatus.full);
    expect(dome.currentOccupancy, 100);
    expect(db.evacuationCenters.map((c) => c.centerName),
        isNot(contains('Saint Julian Academy')));

    // Roads: blocked both ways, listed, and a route in progress is told.
    final edge = geo.geoService.edgeIndex[segmentKey]!;
    expect(edge.isAccessible, isFalse);
    expect(edge.reverse!.isAccessible, isFalse);
    expect(roads.closures.single.roadName, 'Test Road');
    expect(roads.closures.single.reason, 'Fallen tree');
    expect(roads.revision, greaterThan(revisionBefore));

    // Banner and pins.
    expect(sync.alert.headline, 'Typhoon warning');
    expect(sync.alert.level, AlertLevel.warning);
    expect(sync.alert.detail, 'Signal No. 2');
    expect(sync.alert.updatedAt, clock.toLocal());
    expect(sync.incidents.single.note, 'Smoke near the market');
    expect(sync.lastSyncedAt, clock.toLocal());
  });

  test('the banner and pins survive an offline restart', () async {
    await sync.sync();

    // A new process with no network: nothing but SQLite.
    final restarted = newSync(withService: false);
    expect(restarted.alert.headline, alertNotYetSynced().headline,
        reason: 'before the cache is read');
    await restarted.loadCache();

    expect(restarted.alert.headline, 'Typhoon warning');
    expect(restarted.alert.detail, 'Signal No. 2');
    expect(restarted.alert.updatedAt, clock.toLocal(),
        reason: 'the "Updated" time is that of the last good sync');
    expect(restarted.incidents.single.position.latitude, 10.949);
    await restarted.sync(); // and syncing without a server is a quiet no-op
    expect(restarted.alert.headline, 'Typhoon warning');
  });

  test('an unchanged server still refreshes the "Updated" time', () async {
    await sync.sync();
    clock = clock.add(const Duration(minutes: 20));
    await sync.sync();

    expect(sync.lastResult!.outcome, SyncOutcome.upToDate);
    expect(sync.lastSyncedAt, clock.toLocal());
    expect(sync.alert.updatedAt, clock.toLocal());
    expect(sync.alert.headline, 'Typhoon warning');
  });

  test('a failed pull keeps showing the last good copy', () async {
    await sync.sync();

    remote
      ..ledger = const LedgerMeta(currentVersion: 10, graphVersion: kGraphVersion)
      ..disaster = disasterRow('none', 'normal')
      ..failIncidents = StateError('offline');
    clock = clock.add(const Duration(hours: 3));
    await sync.sync();

    expect(sync.lastResult!.outcome, SyncOutcome.failed);
    expect(sync.alert.headline, 'Typhoon warning');
    expect(sync.incidents, hasLength(1));
    expect(sync.lastSyncedAt, DateTime.utc(2026, 10, 2, 8).toLocal(),
        reason: 'the time of the last GOOD sync, not of the attempt');
    expect(geo.geoService.edgeIndex[segmentKey]!.isAccessible, isFalse);
  });

  test('lifting a closure and clearing the alert reach the phone too',
      () async {
    await sync.sync();

    remote
      ..ledger = const LedgerMeta(currentVersion: 10, graphVersion: kGraphVersion)
      ..segments = []
      ..incidents = []
      ..disaster = disasterRow('none', 'normal');
    await sync.sync();

    expect(geo.geoService.edgeIndex[segmentKey]!.isAccessible, isTrue);
    expect(roads.closures, isEmpty);
    expect(sync.incidents, isEmpty);
    expect(sync.alert.headline, 'No active alert');
  });

  test('another road graph version changes nothing on the phone', () async {
    remote.ledger =
        const LedgerMeta(currentVersion: 10, graphVersion: 'poblacion-v2');
    await sync.sync();

    expect(sync.lastResult!.outcome, SyncOutcome.graphMismatch);
    expect(roads.closures, isEmpty);
    expect(sync.alert.headline, alertNotYetSynced().headline);
  });
}
