import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens the phone app or the messaging app. A seam so screens can be tested
/// without a phone.
abstract class Launcher {
  /// Returns whether an app could be opened for [uri].
  Future<bool> open(Uri uri);
}

/// [Launcher] backed by `url_launcher`.
class UrlLauncher implements Launcher {
  const UrlLauncher();

  @override
  Future<bool> open(Uri uri) async {
    try {
      return await launchUrl(uri);
    } catch (_) {
      return false;
    }
  }
}

/// A `tel:` link that opens the dialer with [number] filled in. The user still
/// presses call, so nothing is dialed by accident.
///
/// A Philippine number written with its leading 0 (`0930 920 0205`) is dialed
/// in international form (`tel:+639309200205`), so it works from any SIM.
/// Short codes (`911`, `143`) and numbers already starting with + are kept.
Uri telUri(String number) {
  final cleaned = number.replaceAll(RegExp(r'[^0-9+*#]'), '');
  final dial = RegExp(r'^0[0-9]{9,10}$').hasMatch(cleaned)
      ? '+63${cleaned.substring(1)}'
      : cleaned;
  return Uri(scheme: 'tel', path: dial);
}

/// An `sms:` link that opens the messaging app with [body] filled in. Works
/// without a data connection.
Uri smsUri(List<String> numbers, String body) {
  final recipients = numbers
      .map((n) => n.replaceAll(RegExp(r'[^0-9+]'), ''))
      .where((n) => n.isNotEmpty)
      .join(',');
  // encodeComponent writes spaces as %20; the "+" form shows up literally in
  // some messaging apps.
  return Uri.parse('sms:$recipients?body=${Uri.encodeComponent(body)}');
}

/// The text of a "tell my family" message.
///
/// [languageCode] is one of `en`, `fil`, `hil`. A location, when known, is sent
/// as a map link so the receiver can open it with one tap.
String familyMessage({
  required bool needsHelp,
  required String languageCode,
  LatLng? position,
}) {
  const safe = {
    'en': 'I am safe.',
    'fil': 'Ligtas ako.',
    'hil': 'Luwas ako.',
  };
  const help = {
    'en': 'I need help.',
    'fil': 'Kailangan ko ng tulong.',
    'hil': 'Kinahanglan ko sang bulig.',
  };
  const locationLabel = {
    'en': 'My location',
    'fil': 'Nasaan ako',
    'hil': 'Diin ako',
  };

  final text = (needsHelp ? help : safe)[languageCode] ??
      (needsHelp ? help['en']! : safe['en']!);
  final label = locationLabel[languageCode] ?? locationLabel['en']!;

  final buffer = StringBuffer(text);
  if (position != null) {
    buffer.write(' $label: https://maps.google.com/?q='
        '${position.latitude.toStringAsFixed(5)},'
        '${position.longitude.toStringAsFixed(5)}');
  }
  buffer.write(' (SmartEvac)');
  return buffer.toString();
}
