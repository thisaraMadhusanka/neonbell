/*
 *     Copyright (C) 2026 Valeri Gokadze
 *
 *     Musify is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     Musify is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 *
 *
 *     For more information about Musify, including how to contribute,
 *     please visit: https://github.com/gokadzev/Musify
 */

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/services/neonbell/dynamic_color.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/neonbell_tokens.dart';

ThemeMode themeMode = getThemeMode(themeModeSetting);
Brightness brightness = getBrightnessFromThemeMode(themeMode);

const _pureBlack = Color(0xFF000000);
const _pureBlackElevated = Color(0xFF0A0A0A);
const _pureBlackContainer = Color(0xFF121212);
const _pureBlackContainerHigh = Color(0xFF1A1A1A);

ColorScheme _withPureBlackSurfaces(ColorScheme scheme) => scheme.copyWith(
  surface: _pureBlack,
  surfaceDim: _pureBlack,
  surfaceContainerLowest: _pureBlack,
  surfaceContainerLow: _pureBlackElevated,
  surfaceContainer: _pureBlackContainer,
  surfaceContainerHigh: _pureBlackContainerHigh,
  surfaceContainerHighest: _pureBlackContainerHigh,
);

Brightness getBrightnessFromThemeMode(ThemeMode mode) => switch (mode) {
  ThemeMode.light => Brightness.light,
  ThemeMode.dark => Brightness.dark,
  ThemeMode.system =>
    SchedulerBinding.instance.platformDispatcher.platformBrightness,
};

ThemeMode getThemeMode(int themeModeIndex) {
  const themeModes = ThemeMode.values;
  if (themeModeIndex >= 0 && themeModeIndex < themeModes.length) {
    return themeModes[themeModeIndex];
  }
  return ThemeMode.system;
}

/// Black or white, whichever contrasts better on [color].
Color _onColor(Color color) {
  final luminance = color.computeLuminance();
  final vsWhite = 1.05 / (luminance + 0.05);
  final vsBlack = (luminance + 0.05) / 0.05;
  return vsWhite >= vsBlack ? Colors.white : Colors.black;
}

/// [color] at a fixed HSL lightness, saturation kept vivid.
Color _withLightness(Color color, double lightness) {
  final hsl = HSLColor.fromColor(color);
  return hsl
      .withLightness(lightness)
      .withSaturation(hsl.saturation.clamp(0.35, 0.95))
      .toColor();
}

/// NEONBELL theme. When [palette] is given (v6), the whole control
/// layer follows the playing song's cover colours: accent ->
/// primary/switches/buttons/chips/progress/slider, gradient[1] ->
/// secondary, gradient[2] -> tertiary. Idle palette = neon blue.
/// MaterialApp's AnimatedTheme tweens between palettes, and the
/// palette only changes on track/extraction change, so this never
/// rebuilds per pulse frame.
ThemeData getAppTheme(ColorScheme colorScheme, {DynamicPalette? palette}) {
  final accent = palette?.accent ?? NeonBellColors.primary;
  final secondary = palette?.secondary ?? NeonBellColors.secondary;
  final tertiary = palette?.tertiary ?? NeonBellColors.tertiary;
  final onAccent = _onColor(accent);
  // NEONBELL identity: dark neon scheme is the app default.
  if (colorScheme.brightness == Brightness.dark) {
    colorScheme = colorScheme.copyWith(
      primary: accent,
      onPrimary: onAccent,
      secondary: secondary,
      onSecondary: _onColor(secondary),
      tertiary: tertiary,
      onTertiary: _onColor(tertiary),
      tertiaryContainer: _withLightness(tertiary, 0.18),
      onTertiaryContainer: Colors.white,
      surfaceTint: Colors.transparent,
      surface: NeonBellColors.surface,
      onSurface: NeonBellColors.onSurface,
      onSurfaceVariant: NeonBellColors.neutral,
      surfaceContainerLowest: NeonBellColors.surface,
      surfaceContainerLow: NeonBellColors.card,
      surfaceContainer: NeonBellColors.card,
      surfaceContainerHigh: NeonBellColors.sheet,
      surfaceContainerHighest: NeonBellColors.sheet,
      primaryContainer: _withLightness(accent, 0.22),
      onPrimaryContainer: Colors.white,
      secondaryContainer: NeonBellColors.card,
      onSecondaryContainer: NeonBellColors.onSurface,
      error: NeonBellColors.error,
    );
  }
  final base = colorScheme.brightness == Brightness.light
      ? ThemeData.light()
      : ThemeData.dark();

  final isLight = colorScheme.brightness == Brightness.light;
  // Accent as foreground text/icon colour: lightened on dark,
  // darkened on light, so it stays readable on the surface.
  final accentForeground = _withLightness(accent, isLight ? 0.36 : 0.70);
  final isPureBlack =
      colorScheme.brightness == Brightness.dark && usePureBlackColor.value;

  final bgColor = isLight
      ? colorScheme.surface
      : (isPureBlack ? _pureBlack : NeonBellColors.surface);

  final cardBgColor = isLight
      ? colorScheme.surfaceContainerLow
      : (isPureBlack ? _pureBlackElevated : null);

  // modified color scheme for pure black theme
  final effectiveColorScheme = isPureBlack
      ? _withPureBlackSurfaces(colorScheme)
      : colorScheme;

  return ThemeData(
    scaffoldBackgroundColor: bgColor,
    colorScheme: effectiveColorScheme,
    cardColor: cardBgColor,
    cardTheme: base.cardTheme.copyWith(
      elevation: 0,
      color: cardBgColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    appBarTheme: base.appBarTheme.copyWith(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      foregroundColor: isLight ? effectiveColorScheme.onSurface : Colors.white,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      titleTextStyle: TextStyle(
        fontSize: 30,
        fontFamily: 'paytoneOne',
        fontWeight: FontWeight.w500,
        color: isLight ? effectiveColorScheme.onSurface : Colors.white,
        letterSpacing: -0.5,
      ),
      toolbarHeight: 64,
      iconTheme: IconThemeData(
        color: effectiveColorScheme.onSurfaceVariant,
        size: 24,
      ),
      actionsIconTheme: IconThemeData(
        color: effectiveColorScheme.onSurfaceVariant,
        size: 24,
      ),
    ),
    listTileTheme: base.listTileTheme.copyWith(
      textColor: effectiveColorScheme.onSurface,
      iconColor: effectiveColorScheme.onSurfaceVariant,
    ),
    // v6: explicit control themes bound to the dynamic artwork
    // palette (accent), so switches/buttons/chips/progress/slider
    // follow the song colour; idle accent is neon blue.
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? onAccent
            : effectiveColorScheme.onSurfaceVariant,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? accent
            : Colors.white.withValues(alpha: 0.12),
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? accent
            : Colors.white.withValues(alpha: 0.25),
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: accent,
      linearTrackColor: Colors.white.withValues(alpha: 0.12),
      circularTrackColor: Colors.white.withValues(alpha: 0.12),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: onAccent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: accentForeground),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: accentForeground,
        side: BorderSide(color: accent.withValues(alpha: 0.55)),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: onAccent,
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: accent,
      foregroundColor: onAccent,
    ),
    tabBarTheme: TabBarThemeData(
      indicatorColor: accent,
      labelColor: isLight ? effectiveColorScheme.onSurface : Colors.white,
      unselectedLabelColor: effectiveColorScheme.onSurfaceVariant,
    ),
    chipTheme: base.chipTheme.copyWith(
      selectedColor: accent,
      checkmarkColor: onAccent,
      backgroundColor: Colors.white.withValues(alpha: 0.08),
      side: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
      labelStyle: const TextStyle(color: Colors.white),
      secondaryLabelStyle: TextStyle(color: onAccent),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? accent : Colors.transparent,
      ),
      checkColor: WidgetStatePropertyAll(onAccent),
      side: BorderSide(color: Colors.white.withValues(alpha: 0.4)),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? accent
            : effectiveColorScheme.onSurfaceVariant,
      ),
    ),
    sliderTheme: base.sliderTheme.copyWith(
      year2023: false,
      trackHeight: 6,
      activeTrackColor: accent,
      inactiveTrackColor: Colors.white.withValues(alpha: 0.18),
      thumbColor: Colors.white,
      overlayColor: accent.withValues(alpha: 0.18),
      thumbSize: WidgetStateProperty.all(const Size(20, 20)),
    ),
    bottomSheetTheme: base.bottomSheetTheme.copyWith(
      backgroundColor: isLight
          ? colorScheme.surfaceContainerLow
          : (isPureBlack ? _pureBlackElevated : null),
    ),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      filled: true,
      isDense: true,
      fillColor: isLight
          ? colorScheme.surfaceContainerHighest
          : (isPureBlack
                ? _pureBlackContainerHigh
                : colorScheme.surfaceContainerHigh),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.fromLTRB(18, 14, 20, 14),
    ),
    dialogTheme: base.dialogTheme.copyWith(
      backgroundColor: isLight
          ? colorScheme.surfaceContainerLow
          : (isPureBlack ? _pureBlackContainer : null),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    navigationBarTheme: base.navigationBarTheme.copyWith(
      backgroundColor: bgColor,
      elevation: 0,
      height: 70,
      indicatorColor: effectiveColorScheme.primaryContainer,
      iconTheme: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return IconThemeData(
            color: effectiveColorScheme.onPrimaryContainer,
            size: 24,
          );
        }
        return IconThemeData(
          color: effectiveColorScheme.onSurfaceVariant,
          size: 24,
        );
      }),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return TextStyle(
            color: effectiveColorScheme.onSurface,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          );
        }
        return TextStyle(
          color: effectiveColorScheme.onSurfaceVariant,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        );
      }),
    ),
    navigationRailTheme: base.navigationRailTheme.copyWith(
      backgroundColor: bgColor,
      elevation: 0,
      indicatorColor: effectiveColorScheme.primaryContainer,
      selectedIconTheme: IconThemeData(
        color: effectiveColorScheme.onPrimaryContainer,
        size: 24,
      ),
      unselectedIconTheme: IconThemeData(
        color: effectiveColorScheme.onSurfaceVariant,
        size: 24,
      ),
      selectedLabelTextStyle: TextStyle(
        color: effectiveColorScheme.onSurface,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
      unselectedLabelTextStyle: TextStyle(
        color: effectiveColorScheme.onSurfaceVariant,
        fontSize: 12,
        fontWeight: FontWeight.w500,
      ),
    ),
    popupMenuTheme: base.popupMenuTheme.copyWith(
      color: isLight
          ? colorScheme.surfaceContainerLow
          : (isPureBlack ? _pureBlackContainer : null),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    dividerTheme: base.dividerTheme.copyWith(
      color: effectiveColorScheme.outlineVariant,
      thickness: 1,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: effectiveColorScheme.secondaryContainer,
      closeIconColor: effectiveColorScheme.onSecondaryContainer,
      contentTextStyle: TextStyle(
        color: effectiveColorScheme.onSecondaryContainer,
        fontWeight: FontWeight.w500,
      ),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: effectiveColorScheme.outlineVariant,
          width: 0.2,
        ),
      ),
      elevation: 0,
      actionTextColor: Colors.white,
    ),
    visualDensity: VisualDensity.adaptivePlatformDensity,
    useMaterial3: true,
  );
}
