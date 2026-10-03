import 'dart:async';
import 'dart:math';

import 'package:evacuation_app/data/sync/live_sync.dart';
import 'package:evacuation_app/data/sync/remote_models.dart';
import 'package:evacuation_app/data/sync/sync_service.dart';
import 'package:evacuation_app/presentation/state/database_provider.dart';
import 'package:evacuation_app/presentation/state/geojson_provider.dart';
import 'package:evacuation_app/presentation/state/road_status_provider.dart';
import 'package:evacuation_app/presentation/state/sync_provider.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/live_fakes.dart';
import 'support/sync_fakes.dart';

/// The live channel with a fake server channel: when a pull runs, how a
/// dropped connection is retried, and what pausing and resuming do.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LiveSync', () {
    late FakeLedgerFeed feed;
    late int pulls;

    LiveSync newLive({Random? random}) => LiveSync(
          feed: feed,
          pull: () async => pulls++,
          random: random ?? FixedRandom(0),
        );

    setUp(() {
      feed = FakeLedgerFeed();
      pulls = 0;
    });

    test('the pull delay is always between 0.5 and 2 s and is random', () {
      final seen = <int>{};
      final random = Random(7);
      for (var i = 0; i < 500; i++) {
        final d = LiveSync.pullDelay(random);
        expect(d, greaterThanOrEqualTo(const Duration(milliseconds: 500)));
        expect(d, lessThanOrEqualTo(const Duration(seconds: 2)));
        seen.add(d.inMilliseconds);
      }
      expect(seen.length, greaterThan(100));
      expect(LiveSync.pullDelay(FixedRandom(0)),
          const Duration(milliseconds: 500));
      expect(LiveSync.pullDelay(FixedRandom(99999)),
          const Duration(milliseconds: 2000));
    });

    test('a change is pulled after the delay, not before', () {
      fakeAsync((async) {
        newLive(random: FixedRandom(700)).start(); // 500 + 700 = 1.2 s
        feed.join();

        feed.change();
        async.elapse(const Duration(milliseconds: 1199));
        expect(pulls, 0);
        async.elapse(const Duration(milliseconds: 1));
        expect(pulls, 1);
      });
    });

    test('a burst of changes is one pull', () {
      fakeAsync((async) {
        newLive().start();
        feed.join();

        feed.change();
        async.elapse(const Duration(milliseconds: 200));
        feed.change();
        feed.change();
        async.elapse(const Duration(seconds: 3));
        expect(pulls, 1);

        feed.change(); // a later change gets its own pull
        async.elapse(const Duration(seconds: 3));
        expect(pulls, 2);
      });
    });

    test('start is idempotent and stop unsubscribes', () {
      fakeAsync((async) {
        final live = newLive();
        live.start();
        live.start();
        expect(feed.listenCalls, 1);
        expect(live.isRunning, isTrue);

        final sub = feed.open!;
        live.stop();
        async.flushMicrotasks();
        expect(sub.cancelled, isTrue);
        expect(feed.openCount, 0);
        expect(live.isRunning, isFalse);
      });
    });

    test('stopping drops a pull that was waiting and ignores late events', () {
      fakeAsync((async) {
        final live = newLive()..start();
        feed.join();
        final sub = feed.open!;

        feed.change();
        async.elapse(const Duration(milliseconds: 100));
        live.stop();
        async.elapse(const Duration(seconds: 5));
        expect(pulls, 0);

        sub.onChange(); // an event that was already in flight
        sub.onStatus(false);
        async.elapse(const Duration(minutes: 1));
        expect(pulls, 0);
        expect(feed.listenCalls, 1, reason: 'no reconnect while stopped');
      });
    });

    test('starting again subscribes afresh and does not pull by itself', () {
      fakeAsync((async) {
        final live = newLive()..start();
        feed.join();
        live.stop();
        async.flushMicrotasks();

        live.start();
        feed.join();
        async.elapse(const Duration(seconds: 5));
        expect(feed.listenCalls, 2);
        expect(feed.openCount, 1);
        expect(pulls, 0, reason: 'the resume pull belongs to SyncProvider');
      });
    });

    test('a lost connection is retried with a growing delay, then caught up',
        () {
      fakeAsync((async) {
        newLive().start(); // jitter 0: retries after exactly 1, 2, 4 s
        feed.join();
        expect(feed.listenCalls, 1);

        feed.drop();
        async.flushMicrotasks();
        expect(feed.openCount, 0, reason: 'the broken channel is released');
        async.elapse(const Duration(milliseconds: 999));
        expect(feed.listenCalls, 1);
        async.elapse(const Duration(milliseconds: 1));
        expect(feed.listenCalls, 2);

        feed.drop(); // the retry fails too
        async.elapse(const Duration(milliseconds: 1999));
        expect(feed.listenCalls, 2);
        async.elapse(const Duration(milliseconds: 1));
        expect(feed.listenCalls, 3);

        feed.join(); // back: what was missed is pulled once
        async.elapse(const Duration(seconds: 2));
        expect(pulls, 1);

        feed.drop(); // the delay starts over after a good connection
        async.elapse(const Duration(seconds: 1));
        expect(feed.listenCalls, 4);
      });
    });

    test('the retry delay is capped', () {
      final random = FixedRandom(0);
      expect(LiveSync.retryDelay(0, random), const Duration(seconds: 1));
      expect(LiveSync.retryDelay(3, random), const Duration(seconds: 8));
      expect(LiveSync.retryDelay(5, random), const Duration(seconds: 30));
      expect(LiveSync.retryDelay(500, random), const Duration(seconds: 30));
      expect(LiveSync.retryDelay(500, FixedRandom(999999)),
          const Duration(milliseconds: 30999));
    });

    test('a subscribe that throws is retried quietly', () {
      fakeAsync((async) {
        feed.failListens = 2;
        newLive().start();
        expect(feed.listenCalls, 1);
        async.elapse(const Duration(seconds: 1));
        expect(feed.listenCalls, 2);
        async.elapse(const Duration(seconds: 2));
        expect(feed.listenCalls, 3);
        expect(feed.openCount, 1);
      });
    });

    test('several drop reports for one channel schedule one retry', () {
      fakeAsync((async) {
        newLive().start();
        feed.join();
        final sub = feed.open!;
        sub.onStatus(false); // e.g. channelError, then closed
        sub.onStatus(false);
        async.elapse(const Duration(seconds: 10));
        expect(feed.listenCalls, 2);
      });
    });

    test('a failing pull does not stop the channel', () {
      fakeAsync((async) {
        var attempts = 0;
        final live = LiveSync(
          feed: feed,
          pull: () async {
            attempts++;
            throw StateError('boom');
          },
          random: FixedRandom(0),
        )..start();
        feed.join();
        feed.change();
        async.elapse(const Duration(seconds: 3));
        expect(live.isRunning, isTrue);
        feed.change();
        async.elapse(const Duration(seconds: 3));
        expect(attempts, 2);
      });
    });
  });

  group('SyncProvider lifecycle', () {
    useTempDatabase();

    late GeoJsonProvider geo;
    late FakeLedgerFeed feed;
    late FakeRemote remote;
    late SyncProvider sync;
    var clock = DateTime.utc(2026, 10, 2, 8, 0);

    setUpAll(() async {
      geo = GeoJsonProvider();
      while (geo.isLoading) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      clock = DateTime.utc(2026, 10, 2, 8, 0);
      final db = DatabaseProvider();
      await db.syncEvacuationCentersFromLandmarks();
      feed = FakeLedgerFeed();
      remote = FakeRemote(version: 9)..disaster = disasterRow('none', 'normal');
      sync = SyncProvider(
        db: db,
        roads: RoadStatusProvider(),
        geo: geo,
        service: SyncService(remote: remote, clock: () => clock),
        feed: feed,
        random: FixedRandom(0), // the shortest delay, 0.5 s
      );
    });

    tearDown(() => sync.dispose());

    test('foreground: subscribes; background: unsubscribes; back: both again',
        () async {
      sync.attachToLifecycle();
      expect(feed.openCount, 1);
      expect(sync.isLive, isTrue);

      sync.didChangeAppLifecycleState(AppLifecycleState.inactive);
      expect(feed.openCount, 1, reason: 'inactive is not paused');

      final sub = feed.open!;
      sync.didChangeAppLifecycleState(AppLifecycleState.paused);
      await Future<void>.delayed(Duration.zero);
      expect(sub.cancelled, isTrue);
      expect(feed.openCount, 0);
      expect(sync.isLive, isFalse);
      expect(remote.ledgerReads, 0);

      sync.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(feed.openCount, 1);
      expect(sync.isLive, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(remote.ledgerReads, 1, reason: 'resume pulls at once');
    });

    test('a change pulls after the delay and refreshes "Updated"', () async {
      sync.attachToLifecycle();
      feed.join();
      await sync.sync(); // launch pull
      expect(remote.ledgerReads, 1);

      remote.ledger =
          const LedgerMeta(currentVersion: 10, graphVersion: kGraphVersion);
      clock = clock.add(const Duration(minutes: 5));
      feed.change();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(remote.ledgerReads, 1, reason: 'still inside the delay');

      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(remote.ledgerReads, 2);
      expect(sync.lastResult!.outcome, SyncOutcome.updated);
      expect(sync.lastSyncedAt, clock.toLocal());
    });

    test('a change heard while a pull runs is pulled again afterwards',
        () async {
      sync.attachToLifecycle();
      feed.join();
      await sync.sync();

      remote.ledger =
          const LedgerMeta(currentVersion: 10, graphVersion: kGraphVersion);
      final release = Completer<void>();
      remote.hang = release;
      final running = sync.sync(); // stuck on the server
      feed.change(); // heard during that pull
      await Future<void>.delayed(const Duration(milliseconds: 700));

      remote.ledger =
          const LedgerMeta(currentVersion: 11, graphVersion: kGraphVersion);
      remote.hang = null;
      release.complete();
      await running;
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(sync.lastResult!.version, 11);
    });

    test('without a server nothing goes live', () {
      final off = SyncProvider(
        db: DatabaseProvider(),
        roads: RoadStatusProvider(),
        geo: geo,
        feed: feed, // a feed alone is not enough
      );
      off.attachToLifecycle();
      expect(off.isLive, isFalse);
      expect(feed.listenCalls, 0);
      off.dispose();
    });
  });
}
