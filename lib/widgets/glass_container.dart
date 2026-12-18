// Liquid-glass surface for NEONBELL, adapted from the
// frosted-glass-glow skill recipe to Flutter:
// backdrop blur 16, white 8-12% fill, 1px white 18% border,
// radius 20-28, inner top highlight. Blur is the expensive part:
// keep simultaneous blurred surfaces to nav / mini player /
// headers / controls (<= ~12 per viewport); long lists should use
// [GlassContainer.blur] = false (translucent fill only).

import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:musify/services/neonbell/dynamic_color.dart';

class GlassContainer extends StatelessWidget {
  const GlassContainer({
    super.key,
    required this.child,
    this.radius = 24,
    this.blur = true,
    this.fillAlpha = 0.10,
    this.borderAlpha = 0.18,
    this.tint,
    this.borderColor,
    this.padding,
    this.margin,
  });

  final Widget child;
  final double radius;

  /// Real BackdropFilter blur. Disable inside long scrolling lists.
  final bool blur;
  final double fillAlpha;
  final double borderAlpha;

  /// Optional colour wash (e.g. dynamic artwork accent at low alpha).
  final Color? tint;

  /// Border colour override (e.g. artwork accent rim). Defaults to
  /// white at [borderAlpha].
  final Color? borderColor;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(radius);
    final fill = Color.alphaBlend(
      (tint ?? Colors.white).withValues(alpha: tint == null ? fillAlpha : 0.16),
      Colors.white.withValues(alpha: fillAlpha * 0.6),
    );
    final content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: borderRadius,
        border: Border.all(
          color: borderColor ?? Colors.white.withValues(alpha: borderAlpha),
          width: borderColor == null ? 1 : 1.2,
        ),
        // Inner highlight: bright top edge fading down, the
        // "liquid" sheen from the reference images.
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.14),
            Colors.white.withValues(alpha: 0.02),
            Colors.transparent,
          ],
          stops: const [0, 0.35, 1],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );

    // Real blur only for floating surfaces (nav / mini player /
    // now-playing action bar); RepaintBoundary caps its cost.
    final clipped = RepaintBoundary(
      child: ClipRRect(
        borderRadius: borderRadius,
        child: blur
            ? BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: content,
              )
            : content,
      ),
    );
    return margin == null ? clipped : Padding(padding: margin!, child: clipped);
  }
}

/// Circular liquid-glass icon button (now-playing / nav controls).
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.size = 52,
    this.iconSize = 24,
    this.iconColor = Colors.white,
    this.tint,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;
  final Color iconColor;
  final Color? tint;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    // Accent-reactive by default: disc wash + rim follow the song
    // colour (or chosen accent), same binding as the queue icon
    // and the player ⋮ disc. An explicit [tint] still wins.
    return DynamicAccentBuilder(
      builder: (context, accent) => GlassContainer(
        radius: size / 2,
        tint: tint ?? accent,
        fillAlpha: 0.22,
        borderColor: (tint ?? accent).withValues(alpha: 0.55),
        child: SizedBox.square(
          dimension: size,
          child: IconButton(
            onPressed: onPressed,
            tooltip: tooltip,
            // The glass container is the disc; the themed IconButton
            // disc inside it drew a second ring.
            style: IconButton.styleFrom(
              backgroundColor: Colors.transparent,
              side: BorderSide.none,
            ),
            splashColor: Colors.transparent,
            highlightColor: Colors.transparent,
            icon: Icon(
              icon,
              size: iconSize,
              color: onPressed == null
                  ? iconColor.withValues(alpha: 0.35)
                  : iconColor,
            ),
          ),
        ),
      ),
    );
  }
}

/// Fake glass for cards/rows inside scrolling lists: translucent
/// fill + hairline border + top sheen, NO BackdropFilter (blur in
/// long lists is the FPS trap; see frosted-glass-glow skill budget).
class FakeGlassCard extends StatelessWidget {
  const FakeGlassCard({
    super.key,
    required this.child,
    this.radius = 20,
    this.padding,
    this.margin,
    this.tint,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    return GlassContainer(
      radius: radius,
      blur: false,
      padding: padding,
      margin: margin,
      tint: tint,
      child: child,
    );
  }
}

/// Accent-tinted shimmer placeholder for artwork (replaces a spinner
/// sitting in an empty box). Static under reduced motion.
class ArtworkShimmer extends StatefulWidget {
  const ArtworkShimmer({super.key, required this.size, this.radius = 14});

  final double size;
  final double radius;

  @override
  State<ArtworkShimmer> createState() => _ArtworkShimmerState();
}

class _ArtworkShimmerState extends State<ArtworkShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1300),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = DynamicAccent.instance.accent.value;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = reduceMotion ? 0.5 : _controller.value;
            return DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment(-1.4 + 2.8 * t, -0.4),
                  end: Alignment(-0.2 + 2.8 * t, 0.4),
                  colors: [
                    accent.withValues(alpha: 0.14),
                    Colors.white.withValues(alpha: 0.22),
                    accent.withValues(alpha: 0.14),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
