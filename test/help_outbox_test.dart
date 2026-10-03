import 'package:evacuation_app/data/database/database_helper.dart';
import 'package:evacuation_app/data/help/help_backend.dart';
import 'package:evacuation_app/data/help/help_outbox.dart';
import 'package:evacuation_app/data/help/help_request.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/help_fakes.dart';
import 'support/sync_fakes.dart';

/// The outbox on a real SQLite engine: what is written is what comes back, and
/// it is still there after the database is closed and opened again (a restart).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTempDatabase();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  HelpRequestRecord record(String id, {int minute = 0, String? status}) =>
      HelpRequestRecord(
        requestId: id,
        deviceId: 'device',
        tag: HelpTag.stranded,
        note: 'TEST note',
        contact: '0917',
        latitude: 10.9501,
        longitude: 122.5029,
        accuracyM: 8.5,
        fixTime: DateTime.utc(2026, 10, 2, 7, minute),
        manualLocation: false,
        createdAt: DateTime.utc(2026, 10, 2, 8, minute),
        serverStatus: status,
        receivedAt: status == null ? null : DateTime.utc(2026, 10, 2, 8, 1),
        attempts: 2,
        lastError: 'offline',
      );

  test('a request round-trips with every field', () async {
    final outbox = SqliteHelpOutbox();
    await outbox.save(record('a', status: 'acknowledged'));

    final back = (await outbox.all()).single;
    expect(back.requestId, 'a');
    expect(back.deviceId, 'device');
    expect(back.tag, HelpTag.stranded);
    expect(back.note, 'TEST note');
    expect(back.contact, '0917');
    expect(back.latitude, 10.9501);
    expect(back.longitude, 122.5029);
    expect(back.accuracyM, 8.5);
    expect(back.fixTime!.toUtc(), DateTime.utc(2026, 10, 2, 7));
    expect(back.manualLocation, isFalse);
    expect(back.createdAt.toUtc(), DateTime.utc(2026, 10, 2, 8));
    expect(back.serverStatus, 'acknowledged');
    expect(back.receivedAt!.toUtc(), DateTime.utc(2026, 10, 2, 8, 1));
    expect(back.attempts, 2);
    expect(back.lastError, 'offline');
    expect(back.rejected, isFalse);
    expect(back.cancelRequested, isFalse);
  });

  test('a manual position and the flags round-trip', () async {
    final outbox = SqliteHelpOutbox();
    await outbox.save(record('m').copyWith(
        manualLocation: true,
        accuracyM: null,
        fixTime: null,
        rejected: true,
        cancelRequested: true));
    final back = (await outbox.all()).single;
    expect(back.manualLocation, isTrue);
    expect(back.accuracyM, isNull);
    expect(back.fixTime, isNull);
    expect(back.rejected, isTrue);
    expect(back.cancelRequested, isTrue);
  });

  test('rows come back oldest first; saving again replaces, deleting removes',
      () async {
    final outbox = SqliteHelpOutbox();
    await outbox.save(record('late', minute: 5));
    await outbox.save(record('early', minute: 1));
    expect((await outbox.all()).map((r) => r.requestId), ['early', 'late']);

    await outbox.save(record('early', minute: 1).copyWith(attempts: 9));
    expect((await outbox.all()).first.attempts, 9);
    expect(await outbox.all(), hasLength(2));

    await outbox.delete('early');
    expect((await outbox.all()).map((r) => r.requestId), ['late']);
  });

  test('replace swaps the row for the server\'s id in one step, dropping the '
      'row that already held it', () async {
    final outbox = SqliteHelpOutbox();
    await outbox.save(record('server-id', minute: 1, status: 'acknowledged'));
    await outbox.save(record('local-id', minute: 2));

    await outbox.replace(
        'local-id', record('server-id', minute: 2, status: 'acknowledged'));
    final rows = await outbox.all();
    expect(rows, hasLength(1));
    expect(rows.single.requestId, 'server-id');
    expect(rows.single.createdAt.toUtc(), DateTime.utc(2026, 10, 2, 8, 2));
  });

  test('a request survives the app being closed and opened again, and is '
      'sent with the same id', () async {
    final backend = FakeHelpBackend()..down = const HelpOfflineFailure();
    final first = helpProvider(store: SqliteHelpOutbox(), backend: backend);
    final queued = await first.submit(const HelpDraft(
      tag: HelpTag.trapped,
      location: HelpLocation(latitude: 10.95, longitude: 122.50, manual: true),
      note: 'TEST',
    ));
    expect(queued.isPending, isTrue);

    // The app closes: the database connection goes with it.
    await DatabaseHelper().close();

    backend.down = null;
    final second = helpProvider(store: SqliteHelpOutbox(), backend: backend);
    await second.load();
    expect(second.current!.requestId, queued.requestId);
    expect(second.current!.manualLocation, isTrue);
    expect(second.current!.note, 'TEST');
    expect(second.current!.isPending, isTrue);

    await second.retryPending();
    expect(second.current!.serverStatus, 'new');
    expect(backend.submitted.last.requestId, queued.requestId);

    await DatabaseHelper().close();
    final third = SqliteHelpOutbox();
    expect((await third.all()).single.serverStatus, 'new',
        reason: 'the confirmed status is kept too');
  });

  test('merge adoption leaves one row in SQLite', () async {
    final backend = FakeHelpBackend();
    final store = SqliteHelpOutbox();
    final help = helpProvider(
        store: store, backend: backend, ids: ['first', 'second']);
    await help.submit(const HelpDraft(
        tag: HelpTag.injured,
        location: HelpLocation(latitude: 10.95, longitude: 122.50)));
    backend.mergeInto = 'first';
    await help.submit(const HelpDraft(
        tag: HelpTag.other,
        location: HelpLocation(latitude: 10.95, longitude: 122.50)));

    final rows = await store.all();
    expect(rows.map((r) => r.requestId), ['first']);
    expect(rows.single.tag, HelpTag.other);
  });
}
