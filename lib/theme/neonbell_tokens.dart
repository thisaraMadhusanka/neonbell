import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// NEONBELL identity tokens — v5: neon blue idle accent (pink removed
/// 2026-12-17), violet secondary, volt for active/playing only.
/// Dynamic artwork colour overrides the accent while a song plays.
abstract final class NeonBellColors {
  static const surface = Color(0xFF07060B);
  static const card = Color(0xFF171423);
  static const sheet = Color(0xFF211C33);
  static const onSurface = Color(0xFFF4F1FF);
  static const neutral = Color(0xFFA7A3BC);
  static const primary = Color(0xFF3B5BFF); // neon blue — idle accent
  static const secondary = Color(0xFF8B5CF6); // violet
  static const tertiary = Color(0xFFB6FF2E); // volt — active/playing only
  static const error = Color(0xFFFF2A1F);
}

abstract final class NeonBellType {
  static const display = 'Anton'; // headlines / category heroes only
  static const body = 'Archivo'; // UI + song titles
  static const mono = 'Space Mono'; // BPM / duration / labels
}

/// Main-page spacing scale (v1.1.5 audit): 16 page margin on
/// phones, 24 once the layout is desktop-ish (>=600, the same
/// breakpoint that switches to the navigation rail), section
/// gaps 20-24, card gaps 12-16, even list-row padding.
abstract final class NeonBellSpacing {
  static const pageMarginMobile = 16.0;
  static const pageMarginDesktop = 24.0;
  static const sectionGapTop = 20.0;
  static const sectionTitleBottom = 12.0;
  static const cardGap = 12.0;
  static const rowPaddingHorizontal = 12.0;
  static const rowPaddingVertical = 10.0;

  /// Widest content column on desktop; every main page centres on
  /// this instead of stretching rows/buttons edge to edge.
  static const contentMaxWidth = 880.0;

  /// Desktop navigation-rail width (Material default), subtracted
  /// from the window width to get the real content width.
  static const railWidth = 72.0;

  static double pageMargin(double width) =>
      width >= 600 ? pageMarginDesktop : pageMarginMobile;

  /// Side padding for a page's content column, from the *window*
  /// width: the 16/24 page margin, growing past it once the
  /// content area (window minus the desktop rail) is wider than
  /// [contentMaxWidth], so the column is 880 and centred in the
  /// content area on every page. Computing this from the raw
  /// window width (the old home/equalizer formula) made those
  /// columns narrower than Settings' and misaligned with it.
  static double contentSidePadding(double windowWidth, {bool hasRail = true}) {
    final contentWidth =
        windowWidth - (hasRail && windowWidth >= 600 ? railWidth : 0.0);
    final centred = (contentWidth - contentMaxWidth) / 2;
    final margin = pageMargin(windowWidth);
    return centred > margin ? centred : margin;
  }
}

abstract final class NeonBellShape {
  static const radiusSm = 8.0;
  static const radiusMd = 14.0;
  static const radiusLg = 20.0;
  static const radiusXl = 28.0;
}

/// Liquid-glass tokens (v7.1) for floating surfaces: dialogs, bottom
/// sheets, menus, snack bars, cards and inputs.
///
/// Floating fills stay dark enough (alpha ~0.68) that white text is
/// readable over the neon background, with a white rim border and a
/// faint wash of the dynamic accent (`colorScheme.primary`, which
/// already follows the playing song's cover colour). Real blur is
/// applied by [GlassDialog] and the bottom-sheet utility; theme-only
/// surfaces (menus, snack bars, generic AlertDialogs) get the same
/// translucent fill + rim without blur, since ThemeData cannot blur.
abstract final class NeonBellGlass {
  static const blurSigma = 18.0;
  static const radiusDialog = 28.0;
  static const radiusSheet = 28.0;
  static const radiusMenu = 20.0;
  static const radiusCard = 20.0;
  static const radiusInput = 16.0;
  static const radiusRow = 18.0;

  /// Shared dialog / sheet / menu spacing scale: content inset
  /// 20-24, title-to-content 12-16, gap between actions 8-12.
  /// Every floating surface uses these instead of ad-hoc values so
  /// title, content rows and actions line up on the same edge.
  static const padContent = 24.0; // dialog title/content/actions inset
  static const padSheet = 20.0; // bottom-sheet content inset
  static const gapTitleContent = 16.0;
  static const gapContentActions = 16.0;
  static const gapActions = 12.0; // between action buttons
  static const gapRows = 8.0; // between picker/dialog rows (4+4)

  static bool _isDark(ColorScheme scheme) =>
      scheme.brightness == Brightness.dark;

  /// Fill for floating surfaces (dialog / sheet / menu / snack bar):
  /// dark glass at alpha ~0.68 tinted with the dynamic accent, or
  /// white glass in light mode.
  static Color floatingFill(ColorScheme scheme, {double alpha = 0.68}) {
    final base = _isDark(scheme)
        ? NeonBellColors.sheet.withValues(alpha: alpha)
        : Colors.white.withValues(alpha: alpha + 0.06);
    return Color.alphaBlend(
      scheme.primary.withValues(alpha: _isDark(scheme) ? 0.10 : 0.08),
      base,
    );
  }

  /// Fill for surfaces inset inside a glass dialog/sheet (rows, text
  /// fields, toggle tracks, icon badges): a light wash, no blur.
  static Color insetFill(ColorScheme scheme, {double alpha = 0.08}) =>
      _isDark(scheme)
      ? Colors.white.withValues(alpha: alpha)
      : Colors.black.withValues(alpha: alpha * 0.6);

  /// Accent glass fill for primary actions / selected rows:
  /// translucent dynamic accent, never a solid block.
  static Color accentFill(ColorScheme scheme, {double alpha = 0.42}) =>
      scheme.primary.withValues(alpha: _isDark(scheme) ? alpha : 0.90);

  static Color rimColor(ColorScheme scheme, {double alpha = 0.18}) =>
      _isDark(scheme)
      ? Colors.white.withValues(alpha: alpha)
      : Colors.black.withValues(alpha: alpha * 0.55);

  static BorderSide rimSide(ColorScheme scheme, {double alpha = 0.18}) =>
      BorderSide(color: rimColor(scheme, alpha: alpha));

  static RoundedRectangleBorder shape(
    ColorScheme scheme,
    double radius, {
    double rimAlpha = 0.18,
  }) => RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(radius),
    side: rimSide(scheme, alpha: rimAlpha),
  );

  /// Border for one row of a grouped glass list (first row rounded
  /// on top, last on the bottom, square in between — see
  /// `getItemBorderRadius`). A full border on every row stacked
  /// into a double-bright 2px seam between rows; here the sides
  /// always draw, the rounded ends draw at full rim strength, and
  /// the joins between rows get one faint hairline.
  static Border groupedBorder(BorderRadius radius) {
    // One uniform colour on every side: Flutter refuses to paint a
    // borderRadius with non-uniform border colours (paint assert).
    // The join is thinned by width instead of alpha: a 0.5px bottom
    // on the upper row and no top border on the row below gives a
    // single hairline seam instead of two stacked full borders.
    final rim = Colors.white.withValues(alpha: 0.18);
    return Border(
      left: BorderSide(color: rim),
      right: BorderSide(color: rim),
      // BorderSide.none, not width 0: a 0-width solid side is a
      // hairline border, which Flutter also refuses with a radius.
      top: radius.topLeft.x > 0 ? BorderSide(color: rim) : BorderSide.none,
      bottom: BorderSide(color: rim, width: radius.bottomLeft.x > 0 ? 1 : 0.5),
    );
  }

  /// Glass decoration: translucent fill, white rim, top sheen and a
  /// soft drop shadow. Used over a [BackdropFilter] for dialogs and
  /// sheets, standalone (fake glass) for inset surfaces.
  static BoxDecoration decoration(
    ColorScheme scheme, {
    double radius = radiusDialog,
    Color? fill,
    BorderRadiusGeometry? borderRadius,
    Border? border,
  }) {
    final dark = _isDark(scheme);
    return BoxDecoration(
      color: fill ?? floatingFill(scheme),
      borderRadius: borderRadius ?? BorderRadius.circular(radius),
      border: border ?? Border.all(color: rimColor(scheme)),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.white.withValues(alpha: dark ? 0.10 : 0.35),
          Colors.white.withValues(alpha: 0.02),
          Colors.transparent,
        ],
        stops: const [0, 0.35, 1],
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.35),
          blurRadius: 28,
          offset: const Offset(0, 10),
        ),
      ],
    );
  }

  /// Glass-accent primary button: translucent dynamic accent fill,
  /// accent/white rim, white label on dark. Replaces solid filled
  /// buttons (e.g. the solid blue "Set timer" / "Add playlist").
  static ButtonStyle filledStyle(
    ColorScheme scheme, {
    Color? accent,
    double alpha = 0.42,
  }) {
    final color = accent ?? scheme.primary;
    final dark = _isDark(scheme);
    return FilledButton.styleFrom(
      backgroundColor: color.withValues(alpha: dark ? alpha : 0.90),
      foregroundColor: dark ? Colors.white : scheme.onPrimary,
      disabledBackgroundColor: Colors.white.withValues(alpha: 0.10),
      disabledForegroundColor: scheme.onSurfaceVariant,
      elevation: 0,
      shadowColor: Colors.transparent,
      side: BorderSide(
        color: Color.alphaBlend(
          Colors.white.withValues(alpha: 0.28),
          color.withValues(alpha: 0.70),
        ),
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
    );
  }

  /// Glass secondary button: faint wash fill + white rim.
  static ButtonStyle outlinedStyle(ColorScheme scheme) {
    return OutlinedButton.styleFrom(
      backgroundColor: insetFill(scheme, alpha: 0.06),
      foregroundColor: scheme.onSurface,
      side: rimSide(scheme, alpha: 0.30),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
    );
  }

  /// Glass text-field decoration matching the input theme, for fields
  /// that set their own decoration locally.
  static InputDecoration inputDecoration(
    ColorScheme scheme, {
    String? labelText,
    Widget? prefixIcon,
  }) {
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusInput),
          borderSide: BorderSide(color: color, width: width),
        );
    return InputDecoration(
      labelText: labelText,
      labelStyle: TextStyle(color: scheme.onSurfaceVariant),
      prefixIcon: prefixIcon,
      filled: true,
      fillColor: insetFill(scheme),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: border(rimColor(scheme)),
      enabledBorder: border(rimColor(scheme)),
      focusedBorder: border(scheme.primary.withValues(alpha: 0.85), 1.4),
    );
  }
}

/// Circular glass badge for dialog header icons: translucent accent
/// wash + rim instead of a solid container colour.
class GlassDialogIcon extends StatelessWidget {
  const GlassDialogIcon({
    super.key,
    required this.icon,
    this.color,
    this.size = 56,
    this.iconSize = 28,
  });

  final IconData icon;
  final Color? color;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = color ?? scheme.primary;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.26),
        shape: BoxShape.circle,
        border: Border.all(
          color: Color.alphaBlend(
            Colors.white.withValues(alpha: 0.30),
            accent.withValues(alpha: 0.55),
          ),
        ),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white.withValues(alpha: 0.16), Colors.transparent],
        ),
      ),
      child: Icon(icon, color: accent, size: iconSize),
    );
  }
}

/// AlertDialog-shaped dialog with real liquid glass: [BackdropFilter]
/// blur behind a translucent dark fill, white rim and top sheen.
/// Drop-in replacement for the AlertDialogs in the dialog utilities;
/// generic AlertDialogs elsewhere still get the translucent glass
/// fill + rim from `dialogTheme` (theme cannot blur).
class GlassDialog extends StatelessWidget {
  const GlassDialog({
    super.key,
    this.icon,
    this.title,
    this.titleTextStyle,
    this.content,
    this.actions,
    // Centred like confirmation/create/rename/update dialogs;
    // end-aligned was the odd one out (edit playlist, sleep
    // timer, add-to-playlist, update-available).
    this.actionsAlignment = MainAxisAlignment.center,
  });

  final Widget? icon;
  final Widget? title;
  final TextStyle? titleTextStyle;
  final Widget? content;
  final List<Widget>? actions;
  final MainAxisAlignment actionsAlignment;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(NeonBellGlass.radiusDialog);
    final hasActions = actions != null && actions!.isNotEmpty;
    // One inset (24) for icon/title/content/actions so every edge
    // lines up; title-to-content 16, content-to-actions 16, action
    // buttons 12 apart, 24 below the actions (was 20, with a 24
    // content bottom stacking into a 24 gap above the buttons).
    const inset = NeonBellGlass.padContent;
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      constraints: const BoxConstraints(minWidth: 280, maxWidth: 560),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: NeonBellGlass.blurSigma,
            sigmaY: NeonBellGlass.blurSigma,
          ),
          child: DecoratedBox(
            decoration: NeonBellGlass.decoration(scheme),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (icon != null)
                          Padding(
                            padding: const EdgeInsets.only(
                              top: inset,
                              bottom: 12,
                            ),
                            child: Center(child: icon),
                          ),
                        if (title != null)
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              inset,
                              icon == null ? inset : 0,
                              inset,
                              content == null
                                  ? (hasActions
                                        ? NeonBellGlass.gapContentActions
                                        : inset)
                                  : 0,
                            ),
                            child: DefaultTextStyle(
                              style:
                                  titleTextStyle ??
                                  TextStyle(
                                    color: scheme.onSurface,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 20,
                                  ),
                              textAlign: icon == null
                                  ? TextAlign.start
                                  : TextAlign.center,
                              child: title!,
                            ),
                          ),
                        if (content != null)
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              inset,
                              title == null && icon == null
                                  ? inset
                                  : NeonBellGlass.gapTitleContent,
                              inset,
                              hasActions
                                  ? NeonBellGlass.gapContentActions
                                  : inset,
                            ),
                            child: DefaultTextStyle(
                              style: TextStyle(color: scheme.onSurfaceVariant),
                              child: content!,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (hasActions)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(inset, 0, inset, inset),
                    child: OverflowBar(
                      spacing: NeonBellGlass.gapActions,
                      overflowSpacing: NeonBellGlass.gapActions,
                      alignment: actionsAlignment,
                      children: actions!,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
