// A fake realtime channel for live-sync tests.
import 'dart:math';

import 'package:evacuation_app/data/sync/live_sync.dart';

/// Records every subscription and lets a test play the server's side.
class FakeLedgerFeed implements LedgerFeed {
  final List<FakeLedgerSubscription> subscriptions = [];

  /// Throws from [listen] this many times before it works.
  int failListens = 0;
  int listenCalls = 0;

  /// The subscription events currently go to; null when none is open.
  FakeLedgerSubscription? get open {
    for (final s in subscriptions.reversed) {
      if (!s.cancelled) return s;
    }
    return null;
  }

  int get openCount => subscriptions.where((s) => !s.cancelled).length;

  @override
  LedgerSubscription listen({
    required void Function() onChange,
    required void Function(bool joined) onStatus,
  }) {
    listenCalls++;
    if (failListens > 0) {
      failListens--;
      throw StateError('socket unavailable');
    }
    final sub = FakeLedgerSubscription(onChange, onStatus);
    subscriptions.add(sub);
    return sub;
  }

  void change() => open!.onChange();
  void join() => open!.onStatus(true);
  void drop() => open!.onStatus(false);
}

class FakeLedgerSubscription implements LedgerSubscription {
  FakeLedgerSubscription(this.onChange, this.onStatus);

  final void Function() onChange;
  final void Function(bool joined) onStatus;
  bool cancelled = false;

  @override
  Future<void> cancel() async => cancelled = true;
}

/// A [Random] that always answers [value] (clamped to the range asked for).
class FixedRandom implements Random {
  FixedRandom(this.value);
  final int value;

  @override
  int nextInt(int max) => value < max ? value : max - 1;
  @override
  bool nextBool() => false;
  @override
  double nextDouble() => 0;
}
