// Shared NEONBELL title band for every page with an AppBar.
//
// Before this, each page built its own AppBar: the back button and
// actions sat at the window edge (4px inset) while the content
// column below started at the 16/24 page margin (or the centred
// 880 column on desktop), long titles could wrap inside the 96px
// band, the back icon was Material's arrow on some pages and
// Fluent's on others, and the title centred between the leading
// and actions instead of in the window, so it shifted sideways
// between tab pages (no back button) and pushed pages.
//
// This band: transparent over the neon background, 96px toolbar
// from the theme, Fluent back button whose left edge lines up
// with the content column, actions whose right edge lines up
// with it too, and the title centred in the window itself (via
// titleSpace) so it never shifts with back/actions presence.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/theme/neonbell_tokens.dart';

AppBar neonBellAppBar(
  BuildContext context, {
  String? title,
  List<Widget>? actions,
  bool showBackButton = true,
  VoidCallback? onBack,

  /// Override when the page is not inside the navigation shell
  /// (equalizer opened from the player has no rail beside it).
  double? sidePaddingOverride,
}) {
  final sidePadding =
      sidePaddingOverride ??
      NeonBellSpacing.contentSidePadding(MediaQuery.sizeOf(context).width);
  final canPop = showBackButton && Navigator.of(context).canPop();
  final hasActions = actions != null && actions.isNotEmpty;
  final titleStyle = Theme.of(context).appBarTheme.titleTextStyle;
  return AppBar(
    backgroundColor: Colors.transparent,
    surfaceTintColor: Colors.transparent,
    scrolledUnderElevation: 0,
    elevation: 0,
    automaticallyImplyLeading: false,
    titleSpacing: 0,
    title: const SizedBox.shrink(),
    flexibleSpace: SafeArea(
      bottom: false,
      // Explicit 96 height: a bare Stack here shrink-wraps to the
      // title and pins everything to the top of the band.
      child: SizedBox(
        height: 96,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (title != null)
              Padding(
                // Clear of the back button / actions on both sides
                // so a long title ellipsizes instead of running
                // under them, while staying centred in the window.
                padding: EdgeInsets.symmetric(horizontal: sidePadding + 56),
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: titleStyle,
                ),
              ),
            if (canPop)
              Positioned(
                left: sidePadding,
                top: 0,
                bottom: 0,
                child: Center(
                  child: IconButton(
                    icon: const Icon(FluentIcons.arrow_left_24_regular),
                    tooltip: MaterialLocalizations.of(context)
                        .backButtonTooltip,
                    onPressed: onBack ?? () => Navigator.of(context).maybePop(),
                  ),
                ),
              ),
            if (hasActions)
              Positioned(
                right: sidePadding,
                top: 0,
                bottom: 0,
                child: Center(
                  child: Row(mainAxisSize: MainAxisSize.min, children: actions),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
