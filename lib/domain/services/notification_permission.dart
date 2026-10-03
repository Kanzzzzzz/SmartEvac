import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

/// Whether this app may show notifications on the phone.
enum NotificationAccess {
  /// Notifications are on.
  granted,

  /// Off, and the system will still show its own question if asked.
  denied,

  /// Off, and only the phone's app settings can turn them on.
  blocked,
}

/// A seam over the phone's notification permission, so the prompt can be
/// tested without a phone.
abstract class NotificationPermission {
  Future<NotificationAccess> status();

  /// Shows the system question where there is one and returns the outcome.
  Future<NotificationAccess> request();

  /// Opens this app's page in the phone's settings.
  Future<void> openSettings();
}

/// [NotificationPermission] over `permission_handler`.
///
/// Where the platform cannot answer (desktop, tests, a plugin error) it says
/// [NotificationAccess.granted], so the resident is never nagged about
/// something they cannot change.
class SystemNotificationPermission implements NotificationPermission {
  const SystemNotificationPermission();

  @override
  Future<NotificationAccess> status() => _read(() => Permission.notification.status);

  @override
  Future<NotificationAccess> request() =>
      _read(() => Permission.notification.request());

  @override
  Future<void> openSettings() async {
    try {
      await openAppSettings();
    } catch (e) {
      debugPrint('Could not open the app settings: $e');
    }
  }

  Future<NotificationAccess> _read(Future<PermissionStatus> Function() read) async {
    try {
      final status = await read();
      if (status.isGranted || status.isProvisional || status.isLimited) {
        return NotificationAccess.granted;
      }
      if (status.isPermanentlyDenied || status.isRestricted) {
        return NotificationAccess.blocked;
      }
      // Before Android 13 there is no system question: when notifications are
      // off, only the app's settings page can turn them on.
      if (await _isAndroidBefore13()) return NotificationAccess.blocked;
      return NotificationAccess.denied;
    } catch (e) {
      debugPrint('Notification permission is not available here: $e');
      return NotificationAccess.granted;
    }
  }

  Future<bool> _isAndroidBefore13() async {
    if (!Platform.isAndroid) return false;
    final info = await DeviceInfoPlugin().androidInfo;
    return info.version.sdkInt < 33;
  }
}
