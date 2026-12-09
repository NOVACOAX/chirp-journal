import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/shared/variables.dart';

/// The function `lightColorScheme` returns a ColorScheme based on the selected ColorSchemes enum or a
/// default color scheme if none is provided.
///
/// Args:
///   selected (ColorSchemes): The `selected` parameter in the `lightColorScheme` function is used to
/// determine which color scheme to return based on the `ColorSchemes` enum value provided. If no
/// specific color scheme is selected, it falls back to the default color scheme based on the
/// `appData.value.colorScheme`.
///
/// Returns:
///   The function `lightColorScheme` returns a `ColorScheme` object based on the selected color scheme.
/// The returned `ColorScheme` object contains various color values for different components such as
/// primary, secondary, tertiary, error, background, surface, outline, shadow, and more. The specific
/// color values are defined for each color scheme option (blue, red, default) within the switch
/// statement.
ColorScheme lightColorScheme({ColorSchemes? selected}) {
  selected ??= AppFunctions().getColorSchemeFromString(
    appData.value.colorScheme,
  );
  if (kDebugMode) {
    print('Color Scheme: $selected');
  }
  switch (selected) {
    case ColorSchemes.blue:
      return ColorScheme.fromSeed(
        seedColor: const Color(0xff314074),
        brightness: Brightness.light,
        primary: const Color(0xff314074),
        onPrimary: const Color(0xffffffff),
        primaryContainer: const Color(0xff6372aa),
        onPrimaryContainer: const Color(0xffffffff),
        secondary: const Color(0xff3e4255),
        onSecondary: const Color(0xffffffff),
        secondaryContainer: const Color(0xff6f7489),
        onSecondaryContainer: const Color(0xffffffff),
        tertiary: const Color(0xff573953),
        onTertiary: const Color(0xffffffff),
        tertiaryContainer: const Color(0xff8c6a86),
        onTertiaryContainer: const Color(0xffffffff),
        error: const Color(0xff8c0009),
        onError: const Color(0xffffffff),
        errorContainer: const Color(0xffda342e),
        onErrorContainer: const Color(0xffffffff),
        surface: const Color(0xfffaf8ff),
        onSurface: const Color(0xff1a1b21),
        onSurfaceVariant: const Color(0xff41424b),
        outline: const Color(0xff5e5e67),
        outlineVariant: const Color(0xff797a83),
        shadow: const Color(0xff000000),
        scrim: const Color(0xff000000),
        inverseSurface: const Color(0xff2f3036),
        inversePrimary: const Color(0xffb6c4ff),
      );

    case ColorSchemes.red:
      return ColorScheme.fromSeed(
        seedColor: const Color(0xff80003e),
        brightness: Brightness.light,
        primary: const Color(0xff80003e),
        onPrimary: const Color(0xffffffff),
        primaryContainer: const Color(0xffb72562),
        onPrimaryContainer: const Color(0xffffffff),
        secondary: const Color(0xff712a42),
        onSecondary: const Color(0xffffffff),
        secondaryContainer: const Color(0xffae5a74),
        onSecondaryContainer: const Color(0xffffffff),
        tertiary: const Color(0xff791e00),
        onTertiary: const Color(0xffffffff),
        tertiaryContainer: const Color(0xffb13910),
        onTertiaryContainer: const Color(0xffffffff),
        error: const Color(0xff8c0009),
        onError: const Color(0xffffffff),
        errorContainer: const Color(0xffda342e),
        onErrorContainer: const Color(0xffffffff),
        surface: const Color(0xfffff8f8),
        onSurface: const Color(0xff25181b),
        onSurfaceVariant: const Color(0xff533d42),
        outline: const Color(0xff72585e),
        outlineVariant: const Color(0xff8f747a),
        shadow: const Color(0xff000000),
        scrim: const Color(0xff000000),
        inverseSurface: const Color(0xff3b2d30),
        inversePrimary: const Color(0xffffb1c5),
      );

    default:
      return ColorScheme.fromSeed(
        seedColor: const Color(0xFF596400),
        brightness: Brightness.light,
        primary: const Color(0xFF596400),
        onPrimary: const Color(0xFFFFFFFF),
        primaryContainer: const Color(0xFFDCEB78),
        onPrimaryContainer: const Color(0xFF191E00),
        secondary: const Color(0xFF5D6145),
        onSecondary: const Color(0xFFFFFFFF),
        secondaryContainer: const Color(0xFFE3E5C2),
        onSecondaryContainer: const Color(0xFF1A1D07),
        tertiary: const Color(0xFF3B665B),
        onTertiary: const Color(0xFFFFFFFF),
        tertiaryContainer: const Color(0xFFBDECDE),
        onTertiaryContainer: const Color(0xFF00201A),
        error: const Color(0xFFBA1A1A),
        errorContainer: const Color(0xFFFFDAD6),
        onError: const Color(0xFFFFFFFF),
        onErrorContainer: const Color(0xFF410002),
        surface: const Color(0xFFFFFCF3),
        onSurface: const Color(0xFF1C1C17),
        onSurfaceVariant: const Color(0xFF47483B),
        outline: const Color(0xFF78786A),
        onInverseSurface: const Color(0xFFF3F1E8),
        inverseSurface: const Color(0xFF31312B),
        inversePrimary: const Color(0xFFC0CF5F),
        shadow: const Color(0xFF000000),
        surfaceTint: const Color(0xFF596400),
        outlineVariant: const Color(0xFFC8C7B7),
        scrim: const Color(0xFF000000),
      );
  }
}

/// The function `darkColorScheme` returns a ColorScheme based on the selected ColorSchemes enum or a
/// default color scheme if none is provided.
///
/// Args:
///   selected (ColorSchemes): The `selected` parameter in the `darkColorScheme` function is used to
/// determine which color scheme to return based on the `ColorSchemes` enum value provided. If no
/// specific color scheme is selected, it falls back to the default color scheme based on the
/// `appData.value.colorScheme`.
///
/// Returns:
///   The function `darkColorScheme` returns a `ColorScheme` object based on the selected color scheme.
/// The returned `ColorScheme` object contains various color values for different components such as
/// primary, secondary, tertiary, error, background, surface, outline, shadow, and more. The specific
/// color values are defined for each color scheme option (blue, red, default) within the switch
/// statement.
ColorScheme darkColorScheme({ColorSchemes? selected}) {
  selected ??= AppFunctions().getColorSchemeFromString(
    appData.value.colorScheme,
  );
  if (kDebugMode) {
    print('Color Scheme: $selected');
  }
  switch (selected) {
    case ColorSchemes.blue:
      return ColorScheme.fromSeed(
        seedColor: const Color(0xffbcc8ff),
        brightness: Brightness.dark,
        primary: const Color(0xffbcc8ff),
        onPrimary: const Color(0xff001144),
        primaryContainer: const Color(0xff7f8ec8),
        onPrimaryContainer: const Color(0xff000000),
        secondary: const Color(0xffc6c9e1),
        onSecondary: const Color(0xff111526),
        secondaryContainer: const Color(0xff8c90a6),
        onSecondaryContainer: const Color(0xff000000),
        tertiary: const Color(0xffe8bfde),
        onTertiary: const Color(0xff260d24),
        tertiaryContainer: const Color(0xffaa85a3),
        onTertiaryContainer: const Color(0xff000000),
        error: const Color(0xffffbab1),
        onError: const Color(0xff370001),
        errorContainer: const Color(0xffff5449),
        onErrorContainer: const Color(0xff000000),
        surface: const Color(0xff121318),
        onSurface: const Color(0xfffcfaff),
        onSurfaceVariant: const Color(0xffcacad4),
        outline: const Color(0xffa2a2ac),
        outlineVariant: const Color(0xff82828c),
        shadow: const Color(0xff000000),
        scrim: const Color(0xff000000),
        inverseSurface: const Color(0xffe3e1e9),
        inversePrimary: const Color(0xff36457a),
      );

    case ColorSchemes.red:
      return ColorScheme.fromSeed(
        seedColor: const Color(0xffffb7ca),
        brightness: Brightness.dark,
        primary: const Color(0xffffb7ca),
        onPrimary: const Color(0xff350016),
        primaryContainer: const Color(0xfff55790),
        onPrimaryContainer: const Color(0xff000000),
        secondary: const Color(0xffffb7ca),
        onSecondary: const Color(0xff350016),
        secondaryContainer: const Color(0xffcf7690),
        onSecondaryContainer: const Color(0xff000000),
        tertiary: const Color(0xffffbba7),
        onTertiary: const Color(0xff310700),
        tertiaryContainer: const Color(0xfff0653a),
        onTertiaryContainer: const Color(0xff000000),
        error: const Color(0xffffbab1),
        onError: const Color(0xff370001),
        errorContainer: const Color(0xffff5449),
        onErrorContainer: const Color(0xff000000),
        surface: const Color(0xff1c1013),
        onSurface: const Color(0xfffff9f9),
        onSurfaceVariant: const Color(0xffe3c3c9),
        outline: const Color(0xffb99ba2),
        outlineVariant: const Color(0xff987c82),
        shadow: const Color(0xff000000),
        scrim: const Color(0xff000000),
        inverseSurface: const Color(0xfff5dde1),
        inversePrimary: const Color(0xff910047),
      );

    default:
      return ColorScheme.fromSeed(
        seedColor: const Color(0xFFC0CF5F),
        brightness: Brightness.dark,
        primary: const Color(0xFFC0CF5F),
        onPrimary: const Color(0xFF2D3400),
        primaryContainer: const Color(0xFF434B00),
        onPrimaryContainer: const Color(0xFFDCEB78),
        secondary: const Color(0xFFC6C9A7),
        onSecondary: const Color(0xFF2F321A),
        secondaryContainer: const Color(0xFF46492F),
        onSecondaryContainer: const Color(0xFFE3E5C2),
        tertiary: const Color(0xFFA2D0C2),
        onTertiary: const Color(0xFF06372E),
        tertiaryContainer: const Color(0xFF224E44),
        onTertiaryContainer: const Color(0xFFBDECDE),
        error: const Color(0xFFFFB4AB),
        errorContainer: const Color(0xFF93000A),
        onError: const Color(0xFF690005),
        onErrorContainer: const Color(0xFFFFDAD6),
        surface: const Color(0xFF1C1C17),
        onSurface: const Color(0xFFE5E2DA),
        onSurfaceVariant: const Color(0xFFC8C7B7),
        outline: const Color(0xFF919283),
        onInverseSurface: const Color(0xFF1C1C17),
        inverseSurface: const Color(0xFFE5E2DA),
        inversePrimary: const Color(0xFF596400),
        shadow: const Color(0xFF000000),
        surfaceTint: const Color(0xFFC0CF5F),
        outlineVariant: const Color(0xFF47483B),
        scrim: const Color(0xFF000000),
      );
  }
}
