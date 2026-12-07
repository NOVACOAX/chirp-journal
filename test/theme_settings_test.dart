import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/shared/theme_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final phone = ColorScheme.fromSeed(seedColor: const Color(0xff6750a4));

  test('reads the theme fields from AppData', () {
    final data = AppData()
      ..themeMode = 'dark'
      ..followSystemColors = false
      ..colorScheme = customColorScheme
      ..customSeedColor = 0xff00ff00;
    final settings = ThemeSettings.fromAppData(data);
    expect(settings.mode, ThemeMode.dark);
    expect(settings.followSystemColors, isFalse);
    expect(settings.colorScheme, customColorScheme);
    expect(settings.customSeed, 0xff00ff00);
  });

  test('unknown theme mode names fall back to system', () {
    expect(themeModeFromName('light'), ThemeMode.light);
    expect(themeModeFromName('dark'), ThemeMode.dark);
    expect(themeModeFromName('nope'), ThemeMode.system);
  });

  test('equal settings compare equal, so the theme does not rebuild', () {
    expect(const ThemeSettings(), const ThemeSettings());
    expect(
      const ThemeSettings(),
      isNot(const ThemeSettings(mode: ThemeMode.dark)),
    );
  });

  group('resolveColorSchemes', () {
    test("uses the phone's colors when asked and available", () {
      final (light, dark) = resolveColorSchemes(const ThemeSettings(), phone);
      final expected = ColorScheme.fromSeed(seedColor: phone.primary);
      expect(light.primary, expected.primary);
      expect(dark.brightness, Brightness.dark);
    });

    test('falls back to the preset when the phone has no palette', () {
      final (light, _) = resolveColorSchemes(
        const ThemeSettings(colorScheme: 'ColorSchemes.blue'),
        null,
      );
      expect(light.primary, const Color(0xff314074));
    });

    test('uses the preset when following the phone is off', () {
      final (light, _) = resolveColorSchemes(
        const ThemeSettings(
          followSystemColors: false,
          colorScheme: 'ColorSchemes.blue',
        ),
        phone,
      );
      expect(light.primary, const Color(0xff314074));
    });

    test('builds both schemes from a custom seed', () {
      const seed = 0xff2196f3;
      final (light, dark) = resolveColorSchemes(
        const ThemeSettings(
          followSystemColors: false,
          colorScheme: customColorScheme,
          customSeed: seed,
        ),
        phone,
      );
      expect(
        light.primary,
        ColorScheme.fromSeed(seedColor: const Color(seed)).primary,
      );
      expect(dark.brightness, Brightness.dark);
    });
  });
}
