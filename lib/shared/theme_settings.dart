import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/shared/color_schemes.g.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/material.dart';

/// `AppData.colorScheme` value meaning "use [AppData.customSeedColor]".
const String customColorScheme = 'custom';

/// The theme choices that affect how the app is drawn. Kept separate from
/// [AppData] so the app only rebuilds its theme when one of these changes.
@immutable
class ThemeSettings {
  const ThemeSettings({
    this.mode = ThemeMode.system,
    this.followSystemColors = true,
    this.colorScheme = 'ColorSchemes.green',
    this.customSeed,
  });

  factory ThemeSettings.fromAppData(AppData data) => ThemeSettings(
    mode: themeModeFromName(data.themeMode),
    followSystemColors: data.followSystemColors,
    colorScheme: data.colorScheme,
    customSeed: data.customSeedColor,
  );

  final ThemeMode mode;

  /// Use the phone's colors (Material You, Android 12+) when available.
  final bool followSystemColors;

  /// A `ColorSchemes` preset as a string, or [customColorScheme].
  final String colorScheme;

  /// ARGB seed for [customColorScheme].
  final int? customSeed;

  @override
  bool operator ==(Object other) =>
      other is ThemeSettings &&
      other.mode == mode &&
      other.followSystemColors == followSystemColors &&
      other.colorScheme == colorScheme &&
      other.customSeed == customSeed;

  @override
  int get hashCode =>
      Object.hash(mode, followSystemColors, colorScheme, customSeed);
}

ThemeMode themeModeFromName(String name) => switch (name) {
  'light' => ThemeMode.light,
  'dark' => ThemeMode.dark,
  _ => ThemeMode.system,
};

ColorSchemes? _preset(String value) => switch (value) {
  'ColorSchemes.green' => ColorSchemes.green,
  'ColorSchemes.red' => ColorSchemes.red,
  'ColorSchemes.blue' => ColorSchemes.blue,
  _ => null,
};

/// The light and dark color schemes for [settings].
///
/// [systemLight] is the phone's palette from `DynamicColorBuilder`, or null
/// where there isn't one (iOS, Android before 12). The schemes are rebuilt
/// from its primary color so every Material 3 role (surface containers
/// included) is filled in.
(ColorScheme light, ColorScheme dark) resolveColorSchemes(
  ThemeSettings settings,
  ColorScheme? systemLight,
) {
  Color? seed;
  if (settings.followSystemColors && systemLight != null) {
    seed = systemLight.primary;
  } else if (settings.colorScheme == customColorScheme &&
      settings.customSeed != null) {
    seed = Color(settings.customSeed!);
  }
  if (seed != null) {
    return (
      ColorScheme.fromSeed(seedColor: seed),
      ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.dark),
    );
  }
  final preset = _preset(settings.colorScheme) ?? ColorSchemes.green;
  return (
    lightColorScheme(selected: preset),
    darkColorScheme(selected: preset),
  );
}
