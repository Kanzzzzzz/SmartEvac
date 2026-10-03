import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Tells the phone that `ledger_meta` changed on the server (a web dashboard
/// write bumps its version). An interface so [LiveSync] can be tested with a
/// fake channel and no network.
abstract class LedgerFeed {
  /// Starts listening. [onChange] runs for every change; [onStatus] gets true
  /// when the channel is joined and false when it is lost or could not join.
  LedgerSubscription listen({
    required void Function() onChange,
    required void Function(bool joined) onStatus,
  });
}

abstract class LedgerSubscription {
  Future<void> cancel();
}

/// Keeps one realtime subscription open while the app is in the foreground and
/// starts a pull when the server's ledger changes.
///
/// It only ever says "something changed, pull": the pull itself stays
/// version-gated, so a missed, duplicated or spurious event costs one cheap
/// version read at most. Quiet by design: a lost connection is retried with a
/// growing delay and nothing is reported to the resident.
class LiveSync {
  LiveSync({
    required LedgerFeed feed,
    required Future<void> Function() pull,
    Random? random,
  })  : _feed = feed,
        _pull = pull,
        _random = random ?? Random();

  /// A change is pulled after a random delay in this range, so phones that all
  /// hear the same change do not all hit the server in the same instant.
  static const Duration minPullDelay = Duration(milliseconds: 500);
  static const Duration maxPullDelay = Duration(seconds: 2);

  static const Duration _firstRetry = Duration(seconds: 1);
  static const Duration _longestRetry = Duration(seconds: 30);

  final LedgerFeed _feed;
  final Future<void> Function() _pull;
  final Random _random;

  bool _running = false;
  int _generation = 0; // which subscription events still count
  int _failures = 0;
  bool _catchUp = false; // the connection was lost: pull once it is back
  LedgerSubscription? _subscription;
  Timer? _pullTimer;
  Timer? _retryTimer;

  /// True between [start] and [stop].
  bool get isRunning => _running;

  /// Subscribes. Does nothing when already running.
  void start() {
    if (_running) return;
    _running = true;
    _failures = 0;
    _catchUp = false;
    _open();
  }

  /// Unsubscribes and drops any pull or reconnect that was waiting.
  Future<void> stop() async {
    if (!_running) return;
    _running = false;
    _catchUp = false;
    _pullTimer?.cancel();
    _pullTimer = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    await _close();
  }

  void _open() {
    _retryTimer = null;
    if (!_running) return;
    final generation = ++_generation;
    try {
      _subscription = _feed.listen(
        onChange: () {
          if (generation == _generation) _schedulePull();
        },
        onStatus: (joined) {
          if (generation != _generation) return;
          joined ? _onJoined() : _onLost();
        },
      );
    } catch (e) {
      debugPrint('Live sync could not subscribe: $e');
      _onLost();
    }
  }

  void _onJoined() {
    _failures = 0;
    if (_catchUp) {
      // Changes made while the connection was down were never heard.
      _catchUp = false;
      _schedulePull();
    }
  }

  void _onLost() {
    if (!_running || _retryTimer != null) return;
    _catchUp = true;
    unawaited(_close());
    final delay = retryDelay(_failures++, _random);
    debugPrint('Live sync lost, retrying in ${delay.inMilliseconds} ms');
    _retryTimer = Timer(delay, _open);
  }

  Future<void> _close() async {
    _generation++; // anything the old subscription still says is ignored
    final subscription = _subscription;
    _subscription = null;
    try {
      await subscription?.cancel();
    } catch (e) {
      debugPrint('Live sync could not unsubscribe cleanly: $e');
    }
  }

  void _schedulePull() {
    // A pull already waiting will read the newest version when it runs.
    if (!_running || _pullTimer != null) return;
    _pullTimer = Timer(pullDelay(_random), () {
      _pullTimer = null;
      if (!_running) return;
      unawaited(_pull().catchError((Object e) {
        debugPrint('Live sync pull failed: $e');
      }));
    });
  }

  /// A random time between [minPullDelay] and [maxPullDelay].
  @visibleForTesting
  static Duration pullDelay(Random random) {
    final span = maxPullDelay.inMilliseconds - minPullDelay.inMilliseconds;
    return Duration(
        milliseconds: minPullDelay.inMilliseconds + random.nextInt(span + 1));
  }

  /// 1 s, 2 s, 4 s ... up to 30 s, plus up to a second of jitter.
  @visibleForTesting
  static Duration retryDelay(int failures, Random random) {
    final base = _firstRetry.inMilliseconds * (1 << min(failures, 10));
    final capped = min(base, _longestRetry.inMilliseconds);
    return Duration(milliseconds: capped + random.nextInt(1000));
  }
}

/// [LedgerFeed] over Supabase Realtime with the anon key: every insert, update
/// or delete on `public.ledger_meta`. Read-only.
class SupabaseLedgerFeed implements LedgerFeed {
  SupabaseLedgerFeed(this._client);

  final SupabaseClient _client;
  int _channels = 0; // a channel cannot be subscribed twice; each gets a topic

  @override
  LedgerSubscription listen({
    required void Function() onChange,
    required void Function(bool joined) onStatus,
  }) {
    final channel = _client
        .channel('ledger-meta-${_channels++}')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'ledger_meta',
          callback: (_) => onChange(),
        )
        .subscribe((status, error) {
      onStatus(status == RealtimeSubscribeStatus.subscribed);
    });
    return _SupabaseSubscription(_client, channel);
  }
}

class _SupabaseSubscription implements LedgerSubscription {
  _SupabaseSubscription(this._client, this._channel);

  final SupabaseClient _client;
  final RealtimeChannel _channel;

  @override
  Future<void> cancel() async {
    await _client.removeChannel(_channel);
  }
}
