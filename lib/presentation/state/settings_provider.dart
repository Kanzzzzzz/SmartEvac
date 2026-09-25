import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// In-app text size, applied on top of the system font scale.
enum TextSizePref {
  standard('Standard', 1.0),
  large('Large', 1.15),
  extraLarge('Extra large', 1.3);

  const TextSizePref(this.label, this.factor);
  final String label;
  final double factor;
}

/// Language for the tips and hazard guides. The rest of the interface stays in
/// English for now.
enum AppLanguage {
  en('English', 'en'),
  fil('Filipino', 'fil'),
  hil('Hiligaynon', 'hil');

  const AppLanguage(this.label, this.code);
  final String label;
  final String code;
}

/// Pace used for the ETA on the map. These are planning estimates, not
/// measurements: 83 m/min is the pace the app has always assumed (5 km/h) and
/// the slower ones are conservative allowances.
enum TravelMode {
  walking('Walking', 'Typical adult pace', 83),
  slower('Slower pace', 'Children or older adults', 60),
  mobilityAid('Mobility aid', 'Wheelchair, cane or walker', 50);

  const TravelMode(this.label, this.description, this.metersPerMinute);
  final String label;
  final String description;
  final double metersPerMinute;
}

/// User preferences that change how the app looks or behaves. Persisted in
/// `SharedPreferences`; every setter saves immediately.
class SettingsProvider extends ChangeNotifier {
  SettingsProvider({SharedPreferences? prefs}) : _prefs = prefs {
    if (prefs != null) _readFrom(prefs);
  }

  /// Reads saved preferences so the first frame already uses them.
  static Future<SettingsProvider> load() async {
    try {
      return SettingsProvider(prefs: await SharedPreferences.getInstance());
    } catch (_) {
      return SettingsProvider();
    }
  }

  static const _kThemeMode = 'settings_theme_mode';
  static const _kTextSize = 'settings_text_size';
  static const _kReduceMotion = 'settings_reduce_motion';
  static const _kLanguage = 'settings_language';
  static const _kTravelMode = 'settings_travel_mode';
  static const _kBasemap = 'settings_basemap';

  final SharedPreferences? _prefs;

  ThemeMode _themeMode = ThemeMode.system;
  TextSizePref _textSize = TextSizePref.standard;
  bool _reduceMotion = false;
  AppLanguage _language = AppLanguage.en;
  TravelMode _travelMode = TravelMode.walking;
  String _basemapId = 'standard';

  ThemeMode get themeMode => _themeMode;
  TextSizePref get textSize => _textSize;

  /// True when the user turned animations off inside the app. The system
  /// "remove animations" setting is honored separately by Flutter.
  bool get reduceMotion => _reduceMotion;
  AppLanguage get language => _language;
  TravelMode get travelMode => _travelMode;

  /// Id of the map layer the user last picked (see `Basemaps`). Kept as a
  /// String so this provider does not depend on the map screen.
  String get basemapId => _basemapId;

  void _readFrom(SharedPreferences prefs) {
    _themeMode = _byName(ThemeMode.values, prefs.getString(_kThemeMode),
        ThemeMode.system);
    _textSize = _byName(
        TextSizePref.values, prefs.getString(_kTextSize), TextSizePref.standard);
    _reduceMotion = prefs.getBool(_kReduceMotion) ?? false;
    _language =
        _byName(AppLanguage.values, prefs.getString(_kLanguage), AppLanguage.en);
    _travelMode = _byName(
        TravelMode.values, prefs.getString(_kTravelMode), TravelMode.walking);
    _basemapId = prefs.getString(_kBasemap) ?? 'standard';
  }

  static T _byName<T extends Enum>(List<T> values, String? name, T fallback) {
    for (final v in values) {
      if (v.name == name) return v;
    }
    return fallback;
  }

  void setThemeMode(ThemeMode value) {
    if (value == _themeMode) return;
    _themeMode = value;
    _prefs?.setString(_kThemeMode, value.name);
    notifyListeners();
  }

  void setTextSize(TextSizePref value) {
    if (value == _textSize) return;
    _textSize = value;
    _prefs?.setString(_kTextSize, value.name);
    notifyListeners();
  }

  void setReduceMotion(bool value) {
    if (value == _reduceMotion) return;
    _reduceMotion = value;
    _prefs?.setBool(_kReduceMotion, value);
    notifyListeners();
  }

  void setLanguage(AppLanguage value) {
    if (value == _language) return;
    _language = value;
    _prefs?.setString(_kLanguage, value.name);
    notifyListeners();
  }

  void setTravelMode(TravelMode value) {
    if (value == _travelMode) return;
    _travelMode = value;
    _prefs?.setString(_kTravelMode, value.name);
    notifyListeners();
  }

  void setBasemapId(String value) {
    if (value == _basemapId) return;
    _basemapId = value;
    _prefs?.setString(_kBasemap, value);
    notifyListeners();
  }
}
