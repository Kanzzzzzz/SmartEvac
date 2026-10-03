import 'package:connectivity_plus/connectivity_plus.dart';

/// Whether the phone has a network connection, and when that changes. An
/// interface so the push logic can be tested.
///
/// "Online" means a network is connected, not that the server answers: a
/// subscribe that then fails is simply tried again at the next trigger.
abstract class ConnectivityMonitor {
  Future<bool> isOnline();

  /// True each time a connection appears, false each time the last one goes.
  Stream<bool> get changes;
}

/// [ConnectivityMonitor] over `connectivity_plus`.
class SystemConnectivity implements ConnectivityMonitor {
  static bool _online(List<ConnectivityResult> results) =>
      results.any((r) => r != ConnectivityResult.none);

  @override
  Future<bool> isOnline() async {
    try {
      return _online(await Connectivity().checkConnectivity());
    } catch (_) {
      return true; // cannot tell: try, and let a failure be quiet
    }
  }

  @override
  Stream<bool> get changes => Connectivity().onConnectivityChanged.map(_online);
}
