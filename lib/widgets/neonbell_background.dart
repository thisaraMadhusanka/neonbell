// NEONBELL animated background.
//
// The whole app colour follows the currently playing song's
// artwork (DynamicAccent): soft drifting blobs in the artwork
// colour + a hue-shifted companion over a darkened version of the
// same hue, tweening ~800ms on track change. Idle base is neon
// blue/violet. A dark scrim keeps foreground text AA-readable.

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:musify/services/neonbell/dynamic_color.dart';
import 'package:musify/theme/neonbell_tokens.dart';

class NeonBellBackground extends StatefulWidget {
  const NeonBellBackground({super.key, required this.child});

  final Widget child;

  @override
  State<NeonBellBackground> createState() => _NeonBellBackgroundState();
}

class _NeonBellBackgroundState extends State<NeonBellBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Color _shiftHue(Color color, double degrees) {
    final hsl = HSLColor.fromColor(color);
    final hue = (hsl.hue + degrees) % 360;
    return hsl.withHue(hue < 0 ? hue + 360 : hue).toColor();
  }

  Color _darken(Color color, double lightness) {
    final hsl = HSLColor.fromColor(color);
    return hsl
        .withLightness(lightness)
        .withSaturation((hsl.saturation * 0.85).clamp(0.25, 0.9))
        .toColor();
  }

  @override
  Widget build(BuildContext context) {
    return DynamicAccentBuilder(
      builder: (context, accent) {
        final companion = _shiftHue(accent, 42);
        final deep = _darken(accent, 0.07);
        return AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            final t = _controller.value * math.pi * 2;
            return DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color.alphaBlend(
                      accent.withValues(alpha: 0.28),
                      NeonBellColors.surface,
                    ),
                    deep,
                    NeonBellColors.surface,
                  ],
                  stops: const [0, 0.55, 1],
                ),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _blob(
                    alignment: Alignment(
                      -0.9 + 0.35 * math.sin(t),
                      -1.0 + 0.25 * math.cos(t),
                    ),
                    color: accent,
                    alpha: 0.45,
                  ),
                  _blob(
                    alignment: Alignment(
                      1.0 + 0.3 * math.cos(t * 0.8),
                      -0.35 + 0.35 * math.sin(t * 0.8),
                    ),
                    color: companion,
                    alpha: 0.38,
                  ),
                  _blob(
                    alignment: Alignment(
                      0.55 * math.sin(t * 0.6 + 2),
                      1.05 + 0.2 * math.cos(t * 0.6),
                    ),
                    color: accent,
                    alpha: 0.16,
                  ),
                  // Scrim: keeps foreground text AA-readable even
                  // over bright artwork colours.
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0x2607060B),
                          Color(0x9907060B),
                          Color(0xE607060B),
                        ],
                        stops: [0, 0.55, 1],
                      ),
                    ),
                  ),
                  child!,
                ],
              ),
            );
          },
          child: widget.child,
        );
      },
    );
  }

  Widget _blob({
    required Alignment alignment,
    required Color color,
    required double alpha,
  }) {
    return Align(
      alignment: alignment,
      child: FractionallySizedBox(
        widthFactor: 1.15,
        heightFactor: 0.75,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              colors: [
                color.withValues(alpha: alpha),
                color.withValues(alpha: 0),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
