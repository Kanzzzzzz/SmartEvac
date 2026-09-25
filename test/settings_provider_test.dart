import 'package:evacuation_app/presentation/state/settings_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('defaults follow the system and use the standard walking pace', () async {
    final s = await SettingsProvider.load();
    expect(s.themeMode, ThemeMode.system);
    expect(s.textSize, TextSizePref.standard);
    expect(s.reduceMotion, isFalse);
    expect(s.language, AppLanguage.en);
    expect(s.travelMode, TravelMode.walking);
    // The pace the app assumed before settings existed.
    expect(s.travelMode.metersPerMinute, 83);
  });

  test('changes are saved and restored', () async {
    final s = await SettingsProvider.load();
    s.setThemeMode(ThemeMode.dark);
    s.setTextSize(TextSizePref.large);
    s.setReduceMotion(true);
    s.setLanguage(AppLanguage.hil);
    s.setTravelMode(TravelMode.mobilityAid);

    final restored = await SettingsProvider.load();
    expect(restored.themeMode, ThemeMode.dark);
    expect(restored.textSize, TextSizePref.large);
    expect(restored.reduceMotion, isTrue);
    expect(restored.language, AppLanguage.hil);
    expect(restored.travelMode, TravelMode.mobilityAid);
  });

  test('unknown saved values fall back to defaults', () async {
    SharedPreferences.setMockInitialValues({
      'settings_theme_mode': 'sepia',
      'settings_language': 'klingon',
    });
    final s = await SettingsProvider.load();
    expect(s.themeMode, ThemeMode.system);
    expect(s.language, AppLanguage.en);
  });

  test('listeners are notified only when a value actually changes', () async {
    final s = await SettingsProvider.load();
    var calls = 0;
    s.addListener(() => calls++);
    s.setThemeMode(ThemeMode.system); // already system
    expect(calls, 0);
    s.setThemeMode(ThemeMode.light);
    expect(calls, 1);
  });

  test('slower modes are slower than walking', () {
    expect(TravelMode.slower.metersPerMinute,
        lessThan(TravelMode.walking.metersPerMinute));
    expect(TravelMode.mobilityAid.metersPerMinute,
        lessThan(TravelMode.walking.metersPerMinute));
  });
}
