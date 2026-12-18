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

import 'dart:math' as math;
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:musify/theme/neonbell_tokens.dart';

/// Pinned hero header for artist / playlist / user-songs / folder pages.
///
/// Expanded it shows the artwork with the title under it; scrolling
/// collapses it to the same 96px title band Settings uses (~30px above
/// and below the title), pinned at the top. The band turns near-opaque
/// dark glass with blur as it collapses, so the action buttons and rows
/// scrolling under it never show through or overlap the title — the old
/// transparent FlexibleSpaceBar band (black 45%, title on its bottom
/// edge) let buttons sit right against / behind the title text.
class PlaylistSliverAppBar extends StatelessWidget {
  const PlaylistSliverAppBar({
    super.key,
    required this.title,
    required this.artwork,
    this.leading,
    this.actions,
  });

  final String title;
  final Widget artwork;
  final Widget? leading;
  final List<Widget>? actions;

  /// Settings title-band height: ~30 above + title + ~30 below.
  static const double bandHeight = 96;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final topPadding = MediaQuery.paddingOf(context).top;
    // Back / actions / title align with the content column below
    // (they used to sit at the window edge, 8px in, while rows
    // started at the page margin or the centred 880 column).
    final sidePadding = NeonBellSpacing.contentSidePadding(size.width);
    final expandedHeight = size.width > size.height ? 380.0 : 340.0;

    return SliverPersistentHeader(
      pinned: true,
      delegate: _PlaylistHeaderDelegate(
        title: title,
        artwork: artwork,
        leading: leading,
        actions: actions,
        topPadding: topPadding,
        minExtent: topPadding + bandHeight,
        maxExtent: topPadding + expandedHeight,
        sidePadding: sidePadding,
        titleColor: Theme.of(context).colorScheme.onSurface,
        canPop: Navigator.of(context).canPop(),
      ),
    );
  }
}

class _PlaylistHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _PlaylistHeaderDelegate({
    required this.title,
    required this.artwork,
    required this.leading,
    required this.actions,
    required this.topPadding,
    required this.sidePadding,
    required this.minExtent,
    required this.maxExtent,
    required this.titleColor,
    required this.canPop,
  });

  final String title;
  final Widget artwork;
  final Widget? leading;
  final List<Widget>? actions;
  final double topPadding;
  final double sidePadding;
  @override
  final double minExtent;
  @override
  final double maxExtent;
  final Color titleColor;
  final bool canPop;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final range = math.max(1, maxExtent - minExtent);
    final t = (shrinkOffset / range).clamp(0.0, 1.0);
    // Artwork is gone well before the band is fully collapsed so it can
    // never sit behind the title / buttons.
    final artworkOpacity = (1 - t * 1.6).clamp(0.0, 1.0);
    final bandAlpha = lerpDouble(0.18, 0.92, t)!;
    final titleFontSize = lerpDouble(30, 24, t)!;
    // Expanded: title under the artwork. Collapsed: centred in the
    // 96px band (~30px clear above and below, like Settings).
    final titleBottom = lerpDouble(20, 30, t)!;

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20 * t, sigmaY: 20 * t),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: bandAlpha),
            border: Border(
              bottom: BorderSide(
                color: Colors.white.withValues(alpha: 0.18 * t),
              ),
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (artworkOpacity > 0)
                Positioned.fill(
                  top: topPadding + 56,
                  bottom: 76,
                  child: IgnorePointer(
                    ignoring: t > 0.4,
                    child: Opacity(
                      opacity: artworkOpacity,
                      child: Transform.scale(
                        scale: 1 - 0.12 * t,
                        child: Center(child: artwork),
                      ),
                    ),
                  ),
                ),
              Positioned(
                // Clear of the 48px back/action buttons on both
                // sides so a long title never runs under them.
                left: sidePadding + 56,
                right: sidePadding + 56,
                bottom: titleBottom,
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: titleFontSize,
                    fontWeight: FontWeight.w700,
                    color: titleColor,
                    letterSpacing: 0,
                    height: 1.15,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Positioned(
                left: sidePadding,
                top: topPadding + (PlaylistSliverAppBar.bandHeight - 48) / 2,
                width: 48,
                height: 48,
                child:
                    leading ??
                    (canPop ? const BackButton() : const SizedBox.shrink()),
              ),
              if (actions != null && actions!.isNotEmpty)
                Positioned(
                  right: sidePadding,
                  top: topPadding + (PlaylistSliverAppBar.bandHeight - 48) / 2,
                  height: 48,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: actions!,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _PlaylistHeaderDelegate oldDelegate) {
    return title != oldDelegate.title ||
        artwork != oldDelegate.artwork ||
        leading != oldDelegate.leading ||
        actions != oldDelegate.actions ||
        topPadding != oldDelegate.topPadding ||
        sidePadding != oldDelegate.sidePadding ||
        minExtent != oldDelegate.minExtent ||
        maxExtent != oldDelegate.maxExtent ||
        titleColor != oldDelegate.titleColor ||
        canPop != oldDelegate.canPop;
  }
}
