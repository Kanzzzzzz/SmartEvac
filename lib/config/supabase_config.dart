import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Where the app finds its Supabase project, and whether it may use it.
///
/// [SupabaseConfig.load] decides once at startup. Two sources, in this order:
///
/// 1. `--dart-define` values (`SUPABASE_URL` and `SUPABASE_ANON_KEY`, both
///    set), for CI or a one-off run.
/// 2. The bundled asset `config/supabase.json`, so a plain `flutter run` and
///    `flutter build apk` need no flags.
///
/// Nothing found, a missing file, bad JSON or an unusable value never throws:
/// the result says why in [problem] and the app runs with sync and officer
/// sign-in off.
@immutable
class SupabaseSettings {
  const SupabaseSettings({
    required this.url,
    required this.anonKey,
    this.problem,
    this.source,
    this.pushTopic = SupabaseConfig.defaultPushTopic,
  });

  /// Nothing usable: sync and sign-in stay off. [problem] says why.
  const SupabaseSettings.off(String this.problem,
      {this.pushTopic = SupabaseConfig.defaultPushTopic})
      : url = '',
        anonKey = '',
        source = null;

  final String url;
  final String anonKey;

  /// The Firebase topic alert notifications are sent to. `alerts` unless
  /// `config/supabase.json` has a valid `pushTopic`. Independent of whether
  /// sync is configured.
  final String pushTopic;

  /// Why the configuration cannot be used, or null when it can.
  final String? problem;

  /// `dart-define` or `config/supabase.json`; null when nothing was read.
  final String? source;

  bool get isConfigured => problem == null;
}

/// Only the **anon** (or publishable) key belongs in the app. The service_role
/// key bypasses row level security and must never ship inside an app, so
/// [SupabaseConfig.problemWith] refuses one wherever it came from.
abstract final class SupabaseConfig {
  /// Declared in `pubspec.yaml` as the `config/` directory (not the file), so a
  /// fresh clone without the real file still builds.
  static const String assetPath = 'config/supabase.json';

  /// The push topic when `config/supabase.json` does not name one.
  static const String defaultPushTopic = 'alerts';

  /// What Firebase accepts as a topic name.
  static final RegExp _topicName = RegExp(r'^[a-zA-Z0-9\-_.~%]{1,900}$');

  static const String _defineUrl = String.fromEnvironment('SUPABASE_URL');
  static const String _defineKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// Reads the configuration: defines first, then the bundled file. The
  /// parameters exist so tests can supply their own values and bundle.
  static Future<SupabaseSettings> load({
    AssetBundle? bundle,
    String defineUrl = _defineUrl,
    String defineKey = _defineKey,
  }) async {
    String? fileText;
    // Defines win when both are set, so the file is not even read.
    if (defineUrl.isEmpty || defineKey.isEmpty) {
      try {
        fileText = await (bundle ?? rootBundle).loadString(assetPath);
      } catch (e) {
        debugPrint('No $assetPath in this build: $e');
      }
    }
    return resolve(defineUrl: defineUrl, defineKey: defineKey, fileText: fileText);
  }

  /// The pure decision behind [load]. [fileText] is the content of
  /// `config/supabase.json`, or null when it could not be read.
  ///
  /// Defines take precedence only as a pair: with just one of them set, the
  /// file is used (a URL from one place and a key from another would be a
  /// mismatch nobody asked for).
  static SupabaseSettings resolve({
    required String defineUrl,
    required String defineKey,
    String? fileText,
  }) {
    if (defineUrl.isNotEmpty && defineKey.isNotEmpty) {
      return _checked(defineUrl, defineKey, 'dart-define');
    }
    if (fileText == null) {
      return const SupabaseSettings.off(
          '$assetPath is not in this build (copy config/supabase.example.json '
          'to $assetPath and fill it in)');
    }
    final Object? decoded;
    try {
      decoded = json.decode(fileText);
    } on FormatException {
      return const SupabaseSettings.off('$assetPath is not valid JSON');
    }
    if (decoded is! Map) {
      return const SupabaseSettings.off('$assetPath is not a JSON object');
    }
    final topic = _topicFrom(decoded['pushTopic']);
    final url = decoded['SUPABASE_URL'];
    final key = decoded['SUPABASE_ANON_KEY'];
    if (url is! String || key is! String) {
      return SupabaseSettings.off(
          '$assetPath needs string values for SUPABASE_URL and '
          'SUPABASE_ANON_KEY',
          pushTopic: topic);
    }
    return _checked(url.trim(), key.trim(), assetPath, pushTopic: topic);
  }

  /// The optional `pushTopic`: a valid topic name, else the default.
  static String _topicFrom(Object? value) {
    if (value is! String) return defaultPushTopic;
    final topic = value.trim();
    if (_topicName.hasMatch(topic)) return topic;
    if (topic.isNotEmpty) {
      debugPrint('Ignoring pushTopic "$topic": not a valid topic name');
    }
    return defaultPushTopic;
  }

  static SupabaseSettings _checked(String url, String key, String source,
      {String pushTopic = defaultPushTopic}) {
    final problem = problemWith(url, key);
    return problem == null
        ? SupabaseSettings(
            url: url, anonKey: key, source: source, pushTopic: pushTopic)
        : SupabaseSettings.off('$source: $problem', pushTopic: pushTopic);
  }

  /// Why [url] and [key] cannot be used, or null when they can.
  static String? problemWith(String url, String key) {
    if (url.isEmpty || key.isEmpty) {
      return 'SUPABASE_URL and SUPABASE_ANON_KEY are not set';
    }
    // The example file's placeholders ("YOUR-PROJECT-REF", "YOUR-ANON-KEY...").
    if (url.contains('YOUR-') || key.startsWith('YOUR-')) {
      return 'still has the placeholder values from the example file';
    }
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      return 'SUPABASE_URL is not a valid URL';
    }
    if (key.startsWith('sb_secret_') || jwtRole(key) == 'service_role') {
      return 'Refusing to use a service_role key in the app; use the anon key';
    }
    return null;
  }

  /// The `role` claim of a JWT-style key, or null for anything else.
  static String? jwtRole(String key) {
    final parts = key.split('.');
    if (parts.length != 3) return null;
    try {
      final payload = utf8.decode(base64Url.decode(base64Url.normalize(parts[1])));
      final claims = json.decode(payload);
      return claims is Map ? claims['role'] as String? : null;
    } catch (_) {
      return null;
    }
  }
}
