import 'dart:async';

import 'package:evacuation_app/data/help/help_backend.dart';
import 'package:evacuation_app/data/help/help_outbox.dart';
import 'package:evacuation_app/data/help/help_request.dart';
import 'package:evacuation_app/data/help/help_status.dart';
import 'package:evacuation_app/presentation/state/help_request_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/help_fakes.dart';

/// The outbox, the retry loop, merge adoption, the status shown and "I'm okay
/// now", with a scripted server and an in-memory outbox.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  const draft = HelpDraft(
    tag: HelpTag.trapped,
    location: HelpLocation(
        latitude: 10.9501, longitude: 122.5029, accuracyM: 12),
    note: '  TEST under the roof  ',
    contact: '0917 000 0000',
  );
  const offline = HelpOfflineFailure();

  group('the outbox', () {
    test('a request is on the phone before it is sent, then sent at once',
        () async {
      final store = MemoryHelpOutbox();
      final backend = FakeHelpBackend()..hold = Completer<void>();
      final help = helpProvider(store: store, backend: backend);

      final sending = help.submit(draft);
      await Future<void>.delayed(Duration.zero);

      // The call is in the air: the row is already saved, unconfirmed, with the
      // attempt counted (a send that started may have reached the server).
      final row = store.rows.values.single;
      expect(row.serverStatus, isNull);
      expect(row.attempts, 1);
      expect(row.note, 'TEST under the roof', reason: 'trimmed');
      expect(helpStatusView(row).kind, HelpStatusKind.queued);

      backend.hold!.complete();
      final sent = await sending;
      expect(sent.serverStatus, HelpStatus.newRequest);
      expect(store.rows.values.single.serverStatus, HelpStatus.newRequest);
      expect(backend.submitted.single.deviceId, isNotEmpty);
      expect(backend.submitted.single.tag, HelpTag.trapped);
    });

    test('a failed send stays queued and survives a restart, with the same '
        'request id', () async {
      final store = MemoryHelpOutbox();
      final backend = FakeHelpBackend()..down = offline;
      final first = helpProvider(store: store, backend: backend);

      final queued = await first.submit(draft);
      expect(queued.isPending, isTrue);
      expect(first.online, isFalse);
      expect(store.rows, hasLength(1));

      // The app is closed and opened again: a new provider over the same rows.
      backend.down = null;
      final second = helpProvider(store: store, backend: backend);
      await second.load();
      expect(second.current!.requestId, queued.requestId);
      expect(second.current!.isPending, isTrue);

      await second.retryPending();
      expect(second.current!.serverStatus, HelpStatus.newRequest);
      expect(backend.submitted.map((r) => r.requestId).toSet(),
          {queued.requestId},
          reason: 'every try carries the same id, so a retry cannot create a '
              'second request');
    });

    test('pressing send again while one is still queued updates it in place',
        () async {
      final backend = FakeHelpBackend()..down = offline;
      final help = helpProvider(backend: backend);
      final a = await help.submit(draft);
      final b = await help.submit(const HelpDraft(
        tag: HelpTag.injured,
        location: HelpLocation(latitude: 10.95, longitude: 122.50),
      ));
      expect(help.requests, hasLength(1));
      expect(b.requestId, a.requestId);
      expect(help.current!.tag, HelpTag.injured);
      expect(help.current!.note, isNull);
    });

    test('a manual position is marked manual and carries no accuracy or time',
        () async {
      final backend = FakeHelpBackend();
      final help = helpProvider(backend: backend);
      await help.submit(const HelpDraft(
        tag: HelpTag.stranded,
        location: HelpLocation(
            latitude: 10.95, longitude: 122.50, manual: true),
      ));
      final sent = backend.submitted.single;
      expect(sent.manualLocation, isTrue);
      expect(sent.accuracyM, isNull);
      expect(sent.fixTime, isNull);
    });

    test('with no server connection nothing can be sent', () async {
      final help = helpProvider();
      expect(help.isOff, isTrue);
      await expectLater(help.submit(draft), throwsStateError);
      await help.retryPending(); // a no-op, not an error
    });
  });

  group('retrying', () {
    testWidgets('at launch, every 15 seconds, and not once it is sent',
        (tester) async {
      final store = MemoryHelpOutbox();
      final backend = FakeHelpBackend()..down = offline;
      final earlier = helpProvider(store: store, backend: backend);
      await earlier.submit(draft); // queued before the "restart"
      expect(backend.submitted, hasLength(1));

      final help = helpProvider(store: store, backend: backend);
      await help.start();
      await tester.pump();
      expect(backend.submitted, hasLength(2), reason: 'retried at launch');

      await tester.pump(const Duration(seconds: 14));
      expect(backend.submitted, hasLength(2));
      await tester.pump(const Duration(seconds: 1));
      expect(backend.submitted, hasLength(3), reason: '15 s after launch');
      await tester.pump(const Duration(seconds: 15));
      expect(backend.submitted, hasLength(4));

      backend.down = null;
      await tester.pump(const Duration(seconds: 15));
      expect(backend.submitted, hasLength(5));
      expect(help.current!.serverStatus, HelpStatus.newRequest);

      await tester.pump(const Duration(seconds: 60));
      expect(backend.submitted, hasLength(5), reason: 'sent: no more tries');
      help.dispose();
    });

    testWidgets('when the app comes back to the foreground', (tester) async {
      final backend = FakeHelpBackend()..down = offline;
      final help = helpProvider(backend: backend);
      await help.start();
      await help.submit(draft);
      expect(backend.submitted, hasLength(1));

      backend.down = null;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(backend.submitted, hasLength(2));
      expect(help.current!.serverStatus, HelpStatus.newRequest);
      help.dispose();
    });

    test('two passes at once do not send the same request twice', () async {
      final backend = FakeHelpBackend()..down = offline;
      final help = helpProvider(backend: backend);
      await help.submit(draft);
      final before = backend.submitted.length;

      backend.down = null;
      backend.hold = Completer<void>();
      final a = help.retryPending();
      final b = help.retryPending();
      await Future<void>.delayed(Duration.zero);
      backend.hold!.complete();
      await Future.wait([a, b]);
      expect(backend.submitted.length - before, 1);
    });
  });

  group('the server merges a request into one the device already has open', () {
    test('the phone adopts the id the server answers with', () async {
      final store = MemoryHelpOutbox();
      final backend = FakeHelpBackend();
      final help = helpProvider(
          store: store, backend: backend, ids: ['id-first', 'id-second']);

      final first = await help.submit(draft);
      expect(first.requestId, 'id-first');
      backend.serverStatus['id-first'] = HelpStatus.acknowledged;

      backend.mergeInto = 'id-first';
      final second = await help.submit(const HelpDraft(
        tag: HelpTag.injured,
        location: HelpLocation(latitude: 10.95, longitude: 122.50),
      ));

      expect(backend.submitted.last.requestId, 'id-second',
          reason: 'a new request id per request');
      expect(second.requestId, 'id-first', reason: 'adopted');
      expect(help.requests, hasLength(1));
      expect(store.rows.keys, ['id-first'], reason: 'no row left under the '
          'id the server did not keep');
      expect(help.current!.tag, HelpTag.injured, reason: 'the new details');
      expect(help.current!.serverStatus, HelpStatus.acknowledged,
          reason: 'and the status the server holds, not "new"');
    });

    test('adopts an id the phone never saw, and later calls use it', () async {
      final backend = FakeHelpBackend()..mergeInto = 'id-from-server';
      final help = helpProvider(backend: backend, ids: ['id-local']);
      final sent = await help.submit(draft);
      expect(sent.requestId, 'id-from-server');

      await help.refreshStatus();
      expect(backend.statusCalls, ['id-from-server']);
    });
  });

  group('errors', () {
    test('a validation error stops the retries and is kept for the resident',
        () async {
      final backend = FakeHelpBackend()
        ..failures.add(const HelpValidationFailure(
            'Location is outside the Janiuay area'));
      final help = helpProvider(backend: backend);
      final request = await help.submit(draft);

      expect(request.rejected, isTrue);
      expect(request.isPending, isFalse);
      expect(request.isActive, isFalse);
      expect(request.lastError, 'Location is outside the Janiuay area');
      final view = helpStatusView(request);
      expect(view.kind, HelpStatusKind.rejected);
      expect(view.advice, 'Location is outside the Janiuay area');

      await help.retryPending();
      await help.retryPending();
      expect(backend.submitted, hasLength(1), reason: 'never retried');
    });

    test('a rate limit is not final: it is retried', () async {
      final backend = FakeHelpBackend()
        ..failures.add(const HelpTransientFailure(
            'Too many requests from this device. Try again in a few '
            'minutes.'));
      final help = helpProvider(backend: backend);
      final first = await help.submit(draft);
      expect(first.isPending, isTrue);
      expect(first.rejected, isFalse);

      await help.retryPending();
      expect(help.current!.serverStatus, HelpStatus.newRequest);
      expect(backend.submitted, hasLength(2));
    });

    test('a new request after a refused one starts clean', () async {
      final backend = FakeHelpBackend()
        ..failures.add(const HelpValidationFailure('Invalid tag: x'));
      final help = helpProvider(backend: backend, ids: ['one', 'two']);
      await help.submit(draft);
      final next = await help.submit(draft);
      expect(next.requestId, 'two');
      expect(help.requests, hasLength(1));
      expect(next.serverStatus, HelpStatus.newRequest);
    });
  });

  group('the status the resident reads', () {
    HelpRequestRecord record({String? status, bool rejected = false}) =>
        HelpRequestRecord(
          requestId: 'r',
          deviceId: 'd',
          tag: HelpTag.other,
          latitude: 10.95,
          longitude: 122.5,
          createdAt: DateTime(2026, 10, 2),
          serverStatus: status,
          rejected: rejected,
          lastError: rejected ? 'Note must be 280 characters or fewer' : null,
        );
    const number = '0930 920 0205';

    test('each status says what the server said, no more', () {
      HelpStatusView view(String? s) =>
          helpStatusView(record(status: s), callNumber: number);

      expect(view(null).headline, 'Queued, not sent yet');
      expect(view(null).kind, HelpStatusKind.queued);
      expect(view('new').spoken,
          'Sent, not yet confirmed by MDRRMO. If life-threatening, also call '
          '$number');
      expect(view('acknowledged').headline, 'Received by MDRRMO');
      expect(view('responding').headline, 'MDRRMO is responding');
      expect(view('resolved').kind, HelpStatusKind.resolved);
      expect(view('cancelled').kind, HelpStatusKind.cancelled);
      expect(view('something-new').kind, HelpStatusKind.unknown);
    });

    test('help is never said to be coming before the server says so', () {
      for (final s in [null, 'new', 'resolved', 'cancelled', 'whatever']) {
        final view = helpStatusView(record(status: s), callNumber: number);
        expect(view.helpIsComing, isFalse, reason: 'status $s');
        expect(view.spoken.toLowerCase(), isNot(contains('on the way')));
        expect(view.spoken.toLowerCase(), isNot(contains('responding')));
      }
      expect(helpStatusView(record(status: 'acknowledged')).helpIsComing, isTrue);
      expect(helpStatusView(record(status: 'responding')).helpIsComing, isTrue);
    });

    test('a refused request is "Not sent", with the server\'s reason', () {
      final view = helpStatusView(record(rejected: true));
      expect(view.kind, HelpStatusKind.rejected);
      expect(view.headline, 'Not sent');
      expect(view.advice, 'Note must be 280 characters or fewer');
    });

    test('polling brings the server\'s status onto the phone', () async {
      final backend = FakeHelpBackend();
      final help = helpProvider(backend: backend);
      final sent = await help.submit(draft);

      backend.serverStatus[sent.requestId] = HelpStatus.acknowledged;
      await help.refreshStatus();
      expect(help.current!.serverStatus, HelpStatus.acknowledged);
      expect(help.current!.checkedAt, isNotNull);
      expect(help.online, isTrue);

      backend.serverStatus[sent.requestId] = HelpStatus.responding;
      await help.refreshStatus();
      expect(helpStatusView(help.current!).headline, 'MDRRMO is responding');

      backend.serverStatus[sent.requestId] = HelpStatus.resolved;
      await help.refreshStatus();
      expect(help.current!.isClosed, isTrue);
      expect(help.hasActive, isFalse);

      backend.statusCalls.clear();
      await help.refreshStatus();
      expect(backend.statusCalls, isEmpty, reason: 'a closed request is not '
          'polled');
    });

    test('offline, the last status stays and the phone knows it is offline',
        () async {
      final backend = FakeHelpBackend();
      final help = helpProvider(backend: backend);
      final sent = await help.submit(draft);
      backend.serverStatus[sent.requestId] = HelpStatus.acknowledged;
      await help.refreshStatus();

      backend.down = offline;
      await help.refreshStatus();
      expect(help.online, isFalse);
      expect(help.current!.serverStatus, HelpStatus.acknowledged);
    });

    test('a request the server does not know goes back to queued and is sent '
        'again', () async {
      final backend = FakeHelpBackend();
      final help = helpProvider(backend: backend);
      final sent = await help.submit(draft);
      backend.serverStatus.clear(); // the server lost it

      await help.refreshStatus();
      await Future<void>.delayed(Duration.zero);
      await help.retryPending();
      expect(backend.submitted.map((r) => r.requestId),
          [sent.requestId, sent.requestId]);
      expect(help.current!.serverStatus, HelpStatus.newRequest);
    });
  });

  group('"I\'m okay now"', () {
    test('a request that never left the phone is removed locally, with no '
        'call', () async {
      final store = MemoryHelpOutbox();
      final backend = FakeHelpBackend();
      final help = helpProvider(store: store, backend: backend);
      // Saved, never tried: the provider is not asked to send it.
      await store.save(HelpRequestRecord(
        requestId: 'queued',
        deviceId: 'd',
        tag: HelpTag.other,
        latitude: 10.95,
        longitude: 122.5,
        createdAt: DateTime(2026, 10, 2),
      ));
      await help.load();

      final outcome = await help.cancelActive();
      expect(outcome.kind, HelpCancelKind.removedFromPhone);
      expect(outcome.done, isTrue);
      expect(help.requests, isEmpty);
      expect(store.rows, isEmpty);
      expect(backend.cancelCalls, isEmpty);
      expect(backend.submitted, isEmpty);
    });

    test('a sent request is cancelled on the server, and only then shown as '
        'cancelled', () async {
      final backend = FakeHelpBackend();
      final help = helpProvider(backend: backend);
      final sent = await help.submit(draft);

      final outcome = await help.cancelActive();
      expect(outcome.kind, HelpCancelKind.cancelled);
      expect(backend.cancelCalls, [sent.requestId]);
      expect(backend.serverStatus[sent.requestId], HelpStatus.cancelled);
      expect(help.current!.serverStatus, HelpStatus.cancelled);
      expect(help.hasActive, isFalse);
    });

    test('offline, nothing changes and the message says so', () async {
      final backend = FakeHelpBackend();
      final help = helpProvider(backend: backend);
      final sent = await help.submit(draft);

      backend.down = offline;
      final outcome = await help.cancelActive();
      expect(outcome.kind, HelpCancelKind.offline);
      expect(outcome.done, isFalse);
      expect(outcome.message, contains('offline'));
      expect(outcome.message, contains('still open'));
      expect(help.current!.serverStatus, HelpStatus.newRequest);
      expect(help.current!.requestId, sent.requestId);
      expect(help.current!.cancelRequested, isFalse);
    });

    test('a request MDRRMO already resolved is reported as that', () async {
      final backend = FakeHelpBackend();
      final help = helpProvider(backend: backend);
      final sent = await help.submit(draft);
      backend.serverStatus[sent.requestId] = HelpStatus.resolved;

      final outcome = await help.cancelActive();
      expect(outcome.kind, HelpCancelKind.alreadyResolved);
      expect(help.current!.serverStatus, HelpStatus.resolved);
    });

    test('a send whose answer was lost is cancelled on the server later, not '
        'forgotten and not sent again', () async {
      final backend = FakeHelpBackend()..loseNextResponse = true;
      final help = helpProvider(backend: backend);
      final queued = await help.submit(draft);
      expect(queued.isPending, isTrue, reason: 'the phone cannot tell');
      expect(backend.serverStatus, contains(queued.requestId),
          reason: 'but the server has it');

      backend.down = offline;
      final outcome = await help.cancelActive();
      expect(outcome.kind, HelpCancelKind.queuedUntilOnline);
      expect(help.current!.cancelRequested, isTrue);
      expect(helpStatusView(help.current!).kind, HelpStatusKind.cancelling);

      backend.down = null;
      await help.retryPending();
      expect(backend.cancelCalls.last, queued.requestId);
      expect(backend.serverStatus[queued.requestId], HelpStatus.cancelled);
      expect(backend.submitted, hasLength(1), reason: 'never sent again');
      expect(help.requests, isEmpty);
    });

    test('nothing open: says so', () async {
      final help = helpProvider(backend: FakeHelpBackend());
      expect((await help.cancelActive()).kind, HelpCancelKind.nothingOpen);
    });
  });

  group('the device id and request ids', () {
    test('newUuid makes version 4 UUIDs', () {
      final ids = {for (var i = 0; i < 50; i++) newUuid()};
      expect(ids, hasLength(50));
      for (final id in ids) {
        expect(isUuid(id), isTrue, reason: id);
        expect(id[14], '4');
        expect('89ab', contains(id[19]));
      }
    });

    test('the device id is made once and kept', () async {
      final identity = HelpIdentity();
      final a = await identity.deviceId();
      expect(isUuid(a), isTrue);
      expect(await identity.deviceId(), a);
      expect(await HelpIdentity().deviceId(), a,
          reason: 'a new instance (the next launch) reads the same one');
      final stored = (await SharedPreferences.getInstance())
          .getString(HelpIdentity.deviceIdKey);
      expect(stored, a);
    });

    test('every request from a phone carries its device id, each with its own '
        'request id', () async {
      final backend = FakeHelpBackend();
      final help = helpProvider(backend: backend);
      await help.submit(draft);
      await help.cancelActive();
      await help.submit(draft);
      final [a, b] = backend.submitted;
      expect(a.deviceId, b.deviceId);
      expect(a.requestId, isNot(b.requestId));
    });
  });
}
