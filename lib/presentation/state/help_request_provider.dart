import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../data/help/help_backend.dart';
import '../../data/help/help_outbox.dart';
import '../../data/help/help_request.dart';

/// How a "I'm okay now" ended, with the sentence to show.
enum HelpCancelKind {
  /// Nothing was open.
  nothingOpen,

  /// The request had never been sent; it was removed from the phone.
  removedFromPhone,

  /// The server cancelled it.
  cancelled,

  /// The server had already closed it as resolved.
  alreadyResolved,

  /// The phone could not be sure the server had no copy and could not reach
  /// it: the cancel is saved and goes out when the phone is online.
  queuedUntilOnline,

  /// Offline: nothing changed, the request is still open.
  offline,

  /// The server answered with an error.
  failed,
}

class HelpCancelOutcome {
  const HelpCancelOutcome(this.kind, this.message);

  final HelpCancelKind kind;
  final String message;

  /// True when the request is over (or was never open) as far as the phone
  /// can tell, false when it is still open.
  bool get done => switch (kind) {
        HelpCancelKind.nothingOpen ||
        HelpCancelKind.removedFromPhone ||
        HelpCancelKind.cancelled ||
        HelpCancelKind.alreadyResolved =>
          true,
        _ => false,
      };
}

/// How often an unsent request is retried while the app is open.
const Duration kHelpRetryEvery = Duration(seconds: 15);

/// How often the status screen asks the server for the status while open.
const Duration kHelpPollEvery = Duration(seconds: 10);

/// The resident's help requests: the outbox, sending, retrying, the status and
/// cancelling.
///
/// A request is written to the outbox before anything is sent. It is sent at
/// once, and if that fails it is retried when the app launches, when it
/// resumes, and every [kHelpRetryEvery] while it is open, until the server
/// takes it or refuses it for good. The server answer, never the phone's own
/// hope, decides what the resident is told.
class HelpRequestProvider extends ChangeNotifier with WidgetsBindingObserver {
  /// [backend] is null when the app has no Supabase configuration or it could
  /// not start; nothing can be sent then.
  HelpRequestProvider({
    required HelpOutboxStore store,
    HelpBackend? backend,
    HelpIdentity? identity,
    DateTime Function()? now,
    String Function()? newRequestId,
    this.retryEvery = kHelpRetryEvery,
    this.pollEvery = kHelpPollEvery,
  })  : _store = store,
        _backend = backend,
        _identity = identity ?? HelpIdentity(),
        _now = now ?? DateTime.now,
        _newRequestId = newRequestId ?? newUuid;

  final HelpOutboxStore _store;
  final HelpBackend? _backend;
  final HelpIdentity _identity;
  final DateTime Function() _now;
  final String Function() _newRequestId;

  final Duration retryEvery;

  /// How often the status screen polls; read by the screen.
  final Duration pollEvery;

  /// Oldest first.
  List<HelpRequestRecord> _rows = [];
  bool _loaded = false;
  bool _disposed = false;
  bool? _online;
  Timer? _timer;

  Future<void>? _flushFuture;
  bool _flushAgain = false;
  final Set<String> _inFlight = {};
  bool _refreshing = false;

  /// True when this build has no server connection: no request can be sent.
  bool get isOff => _backend == null;

  bool get loaded => _loaded;

  /// Whether the last call reached the server: null before any call, false
  /// after a call that did not get an answer.
  bool? get online => _online;

  /// Every request on the phone, newest first.
  List<HelpRequestRecord> get requests => _rows.reversed.toList();

  /// The newest request, which the status screen leads with.
  HelpRequestRecord? get current => _rows.isEmpty ? null : _rows.last;

  /// Requests that are not over: waiting to be sent, or open on the server.
  List<HelpRequestRecord> get active =>
      [for (final r in _rows.reversed) if (r.isActive) r];

  bool get hasActive => _rows.any((r) => r.isActive);

  HelpBackend? get backend => _backend;

  /// Whether the resident has already seen the privacy notice. It is shown
  /// once, before the first request is sent.
  Future<bool> privacyAcknowledged() => _identity.privacyAcknowledged();

  Future<void> acknowledgePrivacy() => _identity.acknowledgePrivacy();

  // -- Starting up -----------------------------------------------------------

  /// Reads the outbox from SQLite. Needs no network.
  Future<void> load() async {
    try {
      _rows = await _store.all();
    } catch (e) {
      debugPrint('Could not read the help outbox: $e');
    }
    _loaded = true;
    _notify();
  }

  /// Called once from `main()`: loads the outbox, retries what is waiting and
  /// starts the retry timer and the resume hook.
  Future<void> start() async {
    if (!_loaded) await load();
    WidgetsBinding.instance.addObserver(this);
    _timer ??= Timer.periodic(retryEvery, (_) => unawaited(retryPending()));
    unawaited(_catchUp());
  }

  Future<void> _catchUp() async {
    await retryPending();
    await refreshStatus();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_catchUp());
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // -- Sending ---------------------------------------------------------------

  /// Saves a new request and tries to send it at once. Returns the request as
  /// it stands after that first try (it can have been adopted by the server).
  ///
  /// A request that is still waiting on the phone is updated in place, under
  /// its own id. Otherwise this is a new request with a new id; if the device
  /// already has one open the server merges it and the id the server answers
  /// with is adopted.
  Future<HelpRequestRecord> submit(HelpDraft draft) async {
    if (_backend == null) {
      throw StateError('Help requests cannot be sent in this build');
    }
    final deviceId = await _identity.deviceId();
    final note = _clean(draft.note);
    final contact = _clean(draft.contact);

    // Finished and refused requests are history: a new one starts clean.
    for (final old in _rows.where((r) => !r.isActive).toList()) {
      await _drop(old.requestId);
    }

    final waiting = _rows
        .where((r) =>
            r.isPending &&
            !r.cancelRequested &&
            !_inFlight.contains(r.requestId))
        .lastOrNull;
    final loc = draft.location;
    final record = (waiting ??
            HelpRequestRecord(
              requestId: _newRequestId(),
              deviceId: deviceId,
              tag: draft.tag,
              latitude: loc.latitude,
              longitude: loc.longitude,
              createdAt: _now(),
            ))
        .copyWith(
      tag: draft.tag,
      note: note,
      contact: contact,
      latitude: loc.latitude,
      longitude: loc.longitude,
      accuracyM: loc.accuracyM,
      fixTime: loc.fixTime,
      manualLocation: loc.manual,
      lastError: null,
    );
    await _save(record);
    await retryPending();
    return _byId(record.requestId) ?? current ?? record;
  }

  /// Sends every request that is still waiting. One pass at a time: a call
  /// made while a pass is running makes it look again before it ends, so a
  /// request saved mid-pass is not left for the next tick.
  Future<void> retryPending() {
    if (_backend == null) return Future.value();
    _flushAgain = true;
    return _flushFuture ??= _flush();
  }

  Future<void> _flush() async {
    // Lets retryPending store this future before anything can finish it.
    await null;
    try {
      while (_flushAgain) {
        _flushAgain = false;
        final tried = <String>{};
        while (true) {
          final next = _rows
              .where((r) => _needsWork(r) && !tried.contains(r.requestId))
              .firstOrNull;
          if (next == null) break;
          tried.add(next.requestId);
          final ok = next.cancelRequested
              ? await _sendCancel(next)
              : await _sendSubmit(next);
          // A cancel that did not go through must not be overtaken by a newer
          // request from the same phone: the server would merge the two.
          if (!ok && next.cancelRequested) break;
        }
      }
    } finally {
      // Same step as the last check of _flushAgain: a call that comes after it
      // starts a new pass, one that came before it has been looked at.
      _flushFuture = null;
    }
  }

  bool _needsWork(HelpRequestRecord r) {
    if (r.rejected) return false;
    if (r.cancelRequested) return !r.isClosed;
    return r.isPending;
  }

  Future<bool> _sendSubmit(HelpRequestRecord row) async {
    final id = row.requestId;
    // Counted and saved before the call: a send that was started may have
    // reached the server even if the answer never made it back.
    final tried = row.copyWith(attempts: row.attempts + 1);
    await _save(tried);
    _inFlight.add(id);
    try {
      final result = await _backend!.submit(tried);
      _online = true;
      // Re-read: the resident may have edited or cancelled it meanwhile.
      final now = _byId(id) ?? tried;
      await _replace(
        id,
        now.copyWith(
          requestId: result.requestId,
          serverStatus: result.status,
          receivedAt: result.receivedAt,
          checkedAt: _now(),
          lastError: null,
        ),
      );
      return true;
    } on HelpValidationFailure catch (e) {
      _online = true;
      await _update(id, (r) => r.copyWith(rejected: true, lastError: e.message));
      return false;
    } on HelpFailure catch (e) {
      _online = e is! HelpOfflineFailure;
      await _update(id, (r) => r.copyWith(lastError: e.message));
      return false;
    } finally {
      _inFlight.remove(id);
    }
  }

  Future<bool> _sendCancel(HelpRequestRecord row) async {
    final id = row.requestId;
    try {
      final result = await _backend!.cancel(id);
      _online = true;
      if (result == null || result.status == HelpStatus.cancelled) {
        // Cancelled, or the server never had it: either way it is over.
        await _drop(id);
      } else {
        // Closed some other way before the cancel arrived (resolved).
        await _update(
            id,
            (r) => r.copyWith(
                  serverStatus: result.status,
                  checkedAt: _now(),
                  cancelRequested: false,
                  lastError: null,
                ));
      }
      return true;
    } on HelpFailure catch (e) {
      _online = e is! HelpOfflineFailure;
      await _update(id, (r) => r.copyWith(lastError: e.message));
      return false;
    }
  }

  // -- Status ----------------------------------------------------------------

  /// Asks the server how each open request is doing. Quiet on failure: the
  /// last status stays, with the time it was checked. A request the server
  /// says it does not know goes back to "not sent" and is sent again.
  Future<void> refreshStatus() async {
    final backend = _backend;
    if (backend == null || _refreshing) return;
    final targets = [
      for (final r in _rows)
        if (r.isOnServer && !r.isClosed && !r.cancelRequested) r.requestId,
    ];
    if (targets.isEmpty) return;
    _refreshing = true;
    var resend = false;
    try {
      for (final id in targets) {
        final result = await backend.status(id);
        _online = true;
        final row = _byId(id);
        if (row == null) continue;
        if (result == null) {
          await _save(row.copyWith(
              serverStatus: null, receivedAt: null, checkedAt: null));
          resend = true;
        } else {
          await _save(row.copyWith(
            serverStatus: result.status,
            receivedAt: result.receivedAt,
            checkedAt: _now(),
          ));
        }
      }
    } on HelpFailure catch (e) {
      _online = e is! HelpOfflineFailure;
      _notify();
    } finally {
      _refreshing = false;
    }
    if (resend) unawaited(retryPending());
  }

  // -- "I'm okay now" ---------------------------------------------------------

  /// Withdraws every request that is not over.
  ///
  /// One never sent is simply removed from the phone. One the server has is
  /// cancelled there, and only when the server confirms is it shown as
  /// cancelled: offline, nothing changes and the answer says so. One that was
  /// sent but never confirmed (the phone cannot tell whether the server has
  /// it) is cancelled on the server as soon as there is a connection, and is
  /// not sent again in the meantime.
  Future<HelpCancelOutcome> cancelActive() async {
    final rows = active;
    if (rows.isEmpty) {
      return const HelpCancelOutcome(
          HelpCancelKind.nothingOpen, 'There is no open help request.');
    }
    final outcomes = <HelpCancelOutcome>[];
    for (final row in rows) {
      outcomes.add(await _cancelOne(row));
    }
    // The worst result wins: if any request is still open, say so.
    const order = [
      HelpCancelKind.failed,
      HelpCancelKind.offline,
      HelpCancelKind.queuedUntilOnline,
      HelpCancelKind.alreadyResolved,
      HelpCancelKind.cancelled,
      HelpCancelKind.removedFromPhone,
      HelpCancelKind.nothingOpen,
    ];
    outcomes.sort(
        (a, b) => order.indexOf(a.kind).compareTo(order.indexOf(b.kind)));
    return outcomes.first;
  }

  Future<HelpCancelOutcome> _cancelOne(HelpRequestRecord row) async {
    final backend = _backend;
    final id = row.requestId;

    if (row.isPending) {
      if (row.attempts == 0 && !_inFlight.contains(id)) {
        await _drop(id);
        return const HelpCancelOutcome(HelpCancelKind.removedFromPhone,
            'Your request was removed. It had not been sent.');
      }
      // A send was started, so the server may have it. Do not just forget it:
      // mark it, and let the next pass cancel it on the server.
      await _save(row.copyWith(cancelRequested: true));
      await retryPending();
      if (_byId(id) == null) {
        return const HelpCancelOutcome(HelpCancelKind.cancelled,
            'Cancelled. Your request will not go ahead.');
      }
      final left = _byId(id)!;
      if (left.isClosed) return _resolvedOutcome();
      return HelpCancelOutcome(
          _online == false ? HelpCancelKind.queuedUntilOnline : HelpCancelKind.failed,
          _online == false
              ? "You're offline. We'll tell MDRRMO you are okay as soon as "
                  'this phone is back online.'
              : 'Could not cancel your request right now. We will keep '
                  'trying.');
    }

    if (backend == null) {
      return const HelpCancelOutcome(HelpCancelKind.offline,
          'Sync is off in this build, so this request could not be cancelled.');
    }
    try {
      final result = await backend.cancel(id);
      _online = true;
      if (result == null) {
        await _drop(id);
        return const HelpCancelOutcome(HelpCancelKind.removedFromPhone,
            'MDRRMO has no record of this request. It was removed.');
      }
      final fresh = _byId(id) ?? row;
      await _save(fresh.copyWith(
        serverStatus: result.status,
        checkedAt: _now(),
        lastError: null,
      ));
      if (result.status == HelpStatus.cancelled) {
        return const HelpCancelOutcome(HelpCancelKind.cancelled,
            'Cancelled. MDRRMO has been told you are okay.');
      }
      return _resolvedOutcome();
    } on HelpOfflineFailure {
      _online = false;
      _notify();
      return const HelpCancelOutcome(
          HelpCancelKind.offline,
          "You're offline, so MDRRMO has not been told. Your request is still "
          'open. Try again when you are connected, or call MDRRMO.');
    } on HelpFailure catch (e) {
      return HelpCancelOutcome(
          HelpCancelKind.failed, 'Could not cancel your request: ${e.message}');
    }
  }

  HelpCancelOutcome _resolvedOutcome() => const HelpCancelOutcome(
      HelpCancelKind.alreadyResolved,
      'MDRRMO had already marked this request as resolved.');

  /// Removes a finished or refused request from the phone.
  Future<void> dismiss(String requestId) async {
    final row = _byId(requestId);
    if (row == null || row.isActive) return;
    await _drop(requestId);
  }

  // -- Storage ----------------------------------------------------------------

  HelpRequestRecord? _byId(String id) {
    for (final r in _rows) {
      if (r.requestId == id) return r;
    }
    return null;
  }

  /// Changes the row with this id, if it is still there.
  Future<void> _update(
      String id, HelpRequestRecord Function(HelpRequestRecord) change) async {
    final row = _byId(id);
    if (row != null) await _save(change(row));
  }

  Future<void> _save(HelpRequestRecord record) async {
    final i = _rows.indexWhere((r) => r.requestId == record.requestId);
    if (i == -1) {
      _rows = [..._rows, record]..sort(_oldestFirst);
    } else {
      _rows = [..._rows]..[i] = record;
    }
    await _store.save(record);
    _notify();
  }

  /// Swaps the row saved as [oldId] for [record], which can carry a different
  /// id: the server's, after a merge. A row already holding that id goes.
  Future<void> _replace(String oldId, HelpRequestRecord record) async {
    _rows = [
      for (final r in _rows)
        if (r.requestId != oldId && r.requestId != record.requestId) r,
      record,
    ]..sort(_oldestFirst);
    await _store.replace(oldId, record);
    _notify();
  }

  Future<void> _drop(String id) async {
    _rows = [for (final r in _rows) if (r.requestId != id) r];
    await _store.delete(id);
    _notify();
  }

  static int _oldestFirst(HelpRequestRecord a, HelpRequestRecord b) =>
      a.createdAt.compareTo(b.createdAt);

  /// Trimmed text, or null when nothing is left.
  static String? _clean(String? text) {
    final t = text?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }
}
