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

/// Pure-black mode keeps an opaque black scaffold, but container
/// tokens go translucent so dialogs/sheets/cards still read as glass
/// over the background instead of solid slabs.
ColorScheme _withPureBlackSurfaces(ColorScheme scheme) => scheme.copyWith(
  surface: _pureBlack,
  surfaceDim: _pureBlack,
  surfaceContainerLowest: _pureBlack,
  surfaceContainerLow: _pureBlackElevated.withValues(alpha: 0.55),
  surfaceContainer: _pureBlackContainer.withValues(alpha: 0.62),
  surfaceContainerHigh: _pureBlackContainerHigh.withValues(alpha: 0.68),
  surfaceContainerHighest: _pureBlackContainerHigh.withValues(alpha: 0.75),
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
      tertiaryContainer: _withLightness(tertiary, 0.18).withValues(alpha: 0.45),
      onTertiaryContainer: Colors.white,
      surfaceTint: Colors.transparent,
      surface: NeonBellColors.surface,
      onSurface: NeonBellColors.onSurface,
      onSurfaceVariant: NeonBellColors.neutral,
      surfaceContainerLowest: NeonBellColors.surface,
      // Liquid glass (v7.1): container tokens are translucent so any
      // surface painted from them (dialogs, sheets, rows, chips,
      // sleep-timer selectors) lets the neon background through.
      // Alpha rises with elevation; floating fills stay ~0.68-0.75
      // so white text remains readable.
      surfaceContainerLow: NeonBellColors.card.withValues(alpha: 0.55),
      surfaceContainer: NeonBellColors.card.withValues(alpha: 0.62),
      surfaceContainerHigh: NeonBellColors.sheet.withValues(alpha: 0.68),
      surfaceContainerHighest: NeonBellColors.sheet.withValues(alpha: 0.75),
      primaryContainer: _withLightness(accent, 0.22).withValues(alpha: 0.45),
      onPrimaryContainer: Colors.white,
      secondaryContainer: _withLightness(
        secondary,
        0.22,
      ).withValues(alpha: 0.45),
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

  // Liquid-glass fills for floating surfaces, tinted with the dynamic
  // accent. Dark glass alpha ~0.68 keeps text readable; light mode
  // uses white glass. Real blur is added by GlassDialog / the
  // bottom-sheet utility — theme surfaces get fill + rim only.
  final glassFill = isLight
      ? Color.alphaBlend(
          accent.withValues(alpha: 0.08),
          Colors.white.withValues(alpha: 0.74),
        )
      : Color.alphaBlend(
          accent.withValues(alpha: 0.10),
          (isPureBlack ? _pureBlackContainerHigh : NeonBellColors.sheet)
              .withValues(alpha: 0.68),
        );
  final glassFillStrong = isLight
      ? Color.alphaBlend(
          accent.withValues(alpha: 0.08),
          Colors.white.withValues(alpha: 0.82),
        )
      : Color.alphaBlend(
          accent.withValues(alpha: 0.10),
          (isPureBlack ? _pureBlackContainerHigh : NeonBellColors.sheet)
              .withValues(alpha: 0.76),
        );
  final rimColor = isLight
      ? Colors.black.withValues(alpha: 0.12)
      : Colors.white.withValues(alpha: 0.18);
  final insetFill = isLight
      ? Colors.white.withValues(alpha: 0.45)
      : Colors.white.withValues(alpha: 0.07);
  RoundedRectangleBorder glassShape(double radius) => RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(radius),
    side: BorderSide(color: rimColor),
  );

  final cardBgColor = insetFill;

  // modified color scheme for pure black theme; light mode gets
  // translucent white-glass container tokens to match dark glass.
  final effectiveColorScheme = isPureBlack
      ? _withPureBlackSurfaces(colorScheme)
      : isLight
      ? colorScheme.copyWith(
          surfaceContainerLow: colorScheme.surfaceContainerLow.withValues(
            alpha: 0.55,
          ),
          surfaceContainer: colorScheme.surfaceContainer.withValues(
            alpha: 0.62,
          ),
          surfaceContainerHigh: colorScheme.surfaceContainerHigh.withValues(
            alpha: 0.68,
          ),
          surfaceContainerHighest: colorScheme.surfaceContainerHighest
              .withValues(alpha: 0.75),
        )
      : colorScheme;

  return ThemeData(
    scaffoldBackgroundColor: bgColor,
    colorScheme: effectiveColorScheme,
    cardColor: cardBgColor,
    cardTheme: base.cardTheme.copyWith(
      elevation: 0,
      color: cardBgColor,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      shape: glassShape(NeonBellGlass.radiusCard),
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
      // Title band: ~30px above and ~30px below the 30px title,
      // content loads below it (no overlap, background full).
      toolbarHeight: 96,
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
    // Glass-accent primary buttons: translucent dynamic accent with
    // an accent/white rim — never a solid accent block (the solid
    // blue "Set timer" / "Add playlist" buttons in screenshots).
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: accent.withValues(alpha: isLight ? 0.90 : 0.42),
        foregroundColor: isLight ? onAccent : Colors.white,
        disabledBackgroundColor: Colors.white.withValues(alpha: 0.10),
        disabledForegroundColor: effectiveColorScheme.onSurfaceVariant,
        elevation: 0,
        shadowColor: Colors.transparent,
        side: BorderSide(
          color: Color.alphaBlend(
            Colors.white.withValues(alpha: 0.28),
            accent.withValues(alpha: 0.70),
          ),
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: accentForeground,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        // Same padding as filled/outlined so mixed dialog actions
        // (TextButton cancel + FilledButton confirm) are one height.
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        backgroundColor: insetFill,
        foregroundColor: effectiveColorScheme.onSurface,
        side: BorderSide(
          color: isLight
              ? Colors.black.withValues(alpha: 0.18)
              : Colors.white.withValues(alpha: 0.30),
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: accent.withValues(alpha: isLight ? 0.90 : 0.42),
        foregroundColor: isLight ? onAccent : Colors.white,
        elevation: 0,
        shadowColor: Colors.transparent,
        side: BorderSide(
          color: Color.alphaBlend(
            Colors.white.withValues(alpha: 0.28),
            accent.withValues(alpha: 0.70),
          ),
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: accent.withValues(alpha: isLight ? 0.90 : 0.50),
      foregroundColor: isLight ? onAccent : Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: Color.alphaBlend(
            Colors.white.withValues(alpha: 0.28),
            accent.withValues(alpha: 0.70),
          ),
        ),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        backgroundColor: insetFill,
        foregroundColor: effectiveColorScheme.onSurface,
        side: BorderSide(color: rimColor),
        shape: const CircleBorder(),
      ),
    ),
    tabBarTheme: TabBarThemeData(
      indicatorColor: accent,
      labelColor: isLight ? effectiveColorScheme.onSurface : Colors.white,
      unselectedLabelColor: effectiveColorScheme.onSurfaceVariant,
    ),
    chipTheme: base.chipTheme.copyWith(
      selectedColor: accent.withValues(alpha: isLight ? 0.90 : 0.42),
      checkmarkColor: isLight ? onAccent : Colors.white,
      backgroundColor: insetFill,
      side: BorderSide(color: rimColor),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      labelStyle: TextStyle(color: effectiveColorScheme.onSurface),
      secondaryLabelStyle: TextStyle(color: isLight ? onAccent : Colors.white),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: insetFill,
        foregroundColor: effectiveColorScheme.onSurface,
        selectedBackgroundColor: accent.withValues(
          alpha: isLight ? 0.90 : 0.42,
        ),
        selectedForegroundColor: isLight ? onAccent : Colors.white,
        side: BorderSide(color: rimColor),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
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
    // Floating surfaces: translucent glass fill + white rim. This
    // covers every generic AlertDialog / modal sheet / picker that
    // does not go through GlassDialog or showCustomBottomSheet
    // (settings pickers, backup/restore confirmations, sleep timer).
    bottomSheetTheme: base.bottomSheetTheme.copyWith(
      backgroundColor: glassFill,
      modalBackgroundColor: glassFill,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      modalElevation: 0,
      clipBehavior: Clip.antiAlias,
      // Same handle the custom glass sheet draws (44x5), so modal
      // sheets that opt into a drag handle match it exactly.
      dragHandleColor: effectiveColorScheme.onSurface.withValues(alpha: 0.35),
      dragHandleSize: const Size(44, 5),
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(NeonBellGlass.radiusSheet),
        ),
        side: BorderSide(color: rimColor),
      ),
    ),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      filled: true,
      isDense: true,
      fillColor: insetFill,
      labelStyle: TextStyle(color: effectiveColorScheme.onSurfaceVariant),
      hintStyle: TextStyle(color: effectiveColorScheme.onSurfaceVariant),
      prefixIconColor: effectiveColorScheme.onSurfaceVariant,
      suffixIconColor: effectiveColorScheme.onSurfaceVariant,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(NeonBellGlass.radiusInput),
        borderSide: BorderSide(color: rimColor),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(NeonBellGlass.radiusInput),
        borderSide: BorderSide(color: rimColor),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(NeonBellGlass.radiusInput),
        borderSide: BorderSide(
          color: accent.withValues(alpha: 0.85),
          width: 1.4,
        ),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    dialogTheme: base.dialogTheme.copyWith(
      backgroundColor: glassFill,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: glassShape(NeonBellGlass.radiusDialog),
      clipBehavior: Clip.antiAlias,
      // Same scale as GlassDialog: 24 inset, 24 below the actions.
      // (AlertDialog title/content padding is not themeable; the
      // framework defaults are already 24 / 16, and call sites that
      // overrode them now pass the scale explicitly.)
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      constraints: const BoxConstraints(minWidth: 280, maxWidth: 560),
      iconColor: accentForeground,
      titleTextStyle: TextStyle(
        color: effectiveColorScheme.onSurface,
        fontWeight: FontWeight.w600,
        fontSize: 20,
      ),
      contentTextStyle: TextStyle(
        color: effectiveColorScheme.onSurfaceVariant,
        fontSize: 15,
      ),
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
      color: glassFillStrong,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: 0.35),
      shape: glassShape(NeonBellGlass.radiusMenu),
      // 8 around the menu + the item's own 12 = 20 content inset;
      // first/last items get the same 8 as the sides instead of
      // sitting flush against the rounded corners.
      menuPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      labelTextStyle: WidgetStatePropertyAll(
        TextStyle(color: effectiveColorScheme.onSurface, fontSize: 15),
      ),
      iconColor: accentForeground,
      iconSize: 22,
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(glassFillStrong),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(8),
        shadowColor: WidgetStatePropertyAll(
          Colors.black.withValues(alpha: 0.35),
        ),
        shape: WidgetStatePropertyAll(glassShape(NeonBellGlass.radiusMenu)),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(8)),
      ),
    ),
    dropdownMenuTheme: DropdownMenuThemeData(
      menuStyle: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(glassFillStrong),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(8),
        shape: WidgetStatePropertyAll(glassShape(NeonBellGlass.radiusMenu)),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(8)),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: glassFillStrong,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: rimColor),
      ),
      textStyle: TextStyle(color: effectiveColorScheme.onSurface),
    ),
    expansionTileTheme: ExpansionTileThemeData(
      backgroundColor: insetFill,
      collapsedBackgroundColor: insetFill,
      shape: glassShape(NeonBellGlass.radiusRow),
      collapsedShape: glassShape(NeonBellGlass.radiusRow),
      iconColor: effectiveColorScheme.onSurfaceVariant,
      collapsedIconColor: effectiveColorScheme.onSurfaceVariant,
      textColor: effectiveColorScheme.onSurface,
      collapsedTextColor: effectiveColorScheme.onSurface,
    ),
    dividerTheme: base.dividerTheme.copyWith(color: rimColor, thickness: 1),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: glassFillStrong,
      closeIconColor: effectiveColorScheme.onSurfaceVariant,
      contentTextStyle: TextStyle(
        color: effectiveColorScheme.onSurface,
        fontWeight: FontWeight.w500,
      ),
      behavior: SnackBarBehavior.floating,
      shape: glassShape(NeonBellGlass.radiusMenu),
      elevation: 0,
      actionTextColor: accentForeground,
    ),
    visualDensity: VisualDensity.adaptivePlatformDensity,
    useMaterial3: true,
  );
}
