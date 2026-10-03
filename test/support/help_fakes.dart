// Fakes for the help-request tests: an in-memory outbox and a scripted server.
import 'dart:async';
import 'dart:convert';

import 'package:evacuation_app/data/help/help_backend.dart';
import 'package:evacuation_app/data/help/help_outbox.dart';
import 'package:evacuation_app/data/help/help_request.dart';
import 'package:evacuation_app/presentation/state/help_request_provider.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';

/// A [HelpOutboxStore] that keeps its rows in memory.
class MemoryHelpOutbox implements HelpOutboxStore {
  final Map<String, HelpRequestRecord> rows = {};

  @override
  Future<List<HelpRequestRecord>> all() async => rows.values.toList()
    ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

  @override
  Future<void> save(HelpRequestRecord request) async =>
      rows[request.requestId] = request;

  @override
  Future<void> delete(String requestId) async => rows.remove(requestId);

  @override
  Future<void> replace(String oldId, HelpRequestRecord record) async {
    rows.remove(oldId);
    rows.remove(record.requestId);
    rows[record.requestId] = record;
  }
}

/// A scripted server for `submit_help_request`, `get_help_request_status` and
/// `cancel_help_request`. It keeps what it was sent, like the real one, and a
/// test decides what goes wrong.
class FakeHelpBackend implements HelpBackend {
  /// What [submit] was called with, in order.
  final List<HelpRequestRecord> submitted = [];
  final List<String> statusCalls = [];
  final List<String> cancelCalls = [];

  /// The server's rows: request_id -> status.
  final Map<String, String> serverStatus = {};

  /// Fail the next calls with these, one per call, oldest first. A null entry
  /// lets that call through.
  final List<HelpFailure?> failures = [];

  /// When set, [submit] makes the server merge into this request id (the
  /// device already has it open) instead of creating the one it was sent.
  String? mergeInto;

  /// When set, [submit] waits on it before answering (a slow connection).
  Completer<void>? hold;

  /// Fail every call with this while set (a dead network).
  HelpFailure? down;

  /// The next [submit] reaches the server and creates the request, but the
  /// answer is lost on the way back: the phone sees an offline failure.
  bool loseNextResponse = false;

  DateTime receivedAt = DateTime.utc(2026, 10, 2, 8, 0);

  void _maybeFail() {
    if (down != null) throw down!;
    if (failures.isNotEmpty) {
      final next = failures.removeAt(0);
      if (next != null) throw next;
    }
  }

  @override
  Future<HelpSubmitResult> submit(HelpRequestRecord request) async {
    submitted.add(request);
    if (hold != null) await hold!.future;
    _maybeFail();
    final merged = mergeInto != null && mergeInto != request.requestId;
    final id = merged ? mergeInto! : request.requestId;
    serverStatus.putIfAbsent(id, () => HelpStatus.newRequest);
    if (loseNextResponse) {
      loseNextResponse = false;
      throw const HelpOfflineFailure();
    }
    return HelpSubmitResult(
      requestId: id,
      status: serverStatus[id]!,
      receivedAt: receivedAt,
      merged: merged,
    );
  }

  @override
  Future<HelpStatusResult?> status(String requestId) async {
    statusCalls.add(requestId);
    _maybeFail();
    final s = serverStatus[requestId];
    return s == null ? null : HelpStatusResult(status: s, receivedAt: receivedAt);
  }

  @override
  Future<HelpCancelResult?> cancel(String requestId) async {
    cancelCalls.add(requestId);
    _maybeFail();
    final s = serverStatus[requestId];
    if (s == null) return null;
    if (!HelpStatus.isOpen(s)) {
      return HelpCancelResult(requestId: requestId, status: s, changed: false);
    }
    serverStatus[requestId] = HelpStatus.cancelled;
    return HelpCancelResult(
        requestId: requestId, status: HelpStatus.cancelled, changed: true);
  }
}

/// A provider over [store] and [backend] with ids and clock under the test's
/// control. A null [backend] is a build with no server connection. The device
/// id and the privacy notice live in SharedPreferences: a test that sends sets
/// `SharedPreferences.setMockInitialValues` itself.
HelpRequestProvider helpProvider({
  HelpOutboxStore? store,
  HelpBackend? backend,
  DateTime Function()? now,
  List<String>? ids,
  Duration retryEvery = kHelpRetryEvery,
  Duration pollEvery = kHelpPollEvery,
}) {
  var n = 0;
  var clock = DateTime(2026, 10, 2, 8);
  final queue = ids;
  return HelpRequestProvider(
    store: store ?? MemoryHelpOutbox(),
    backend: backend,
    identity: HelpIdentity(),
    // Every look at the clock is a second later, so requests keep their order.
    now: now ?? () => clock = clock.add(const Duration(seconds: 1)),
    newRequestId: () {
      if (queue != null && n < queue.length) return queue[n++];
      return 'aaaaaaaa-aaaa-4aaa-8aaa-${(++n).toString().padLeft(12, '0')}';
    },
    retryEvery: retryEvery,
    pollEvery: pollEvery,
  );
}

/// Serves a transparent pixel for every map tile, so tests make no network
/// calls.
class BlankTiles extends TileProvider {
  static final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
  );

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(_png);
}
