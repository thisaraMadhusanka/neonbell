import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart';
import 'package:musify/theme/neonbell_tokens.dart';

/// Spotify-like animated neon gradient background for NEONBELL.
///
/// Two soft neon blobs (magenta / violet, with a volt hint) drift slowly
/// over the near-black base. The hue mix shifts per currently playing
/// track (hash of title + artist), so the background colour changes with
/// the song. A dark scrim keeps text contrast AA on the dark base.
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

  /// Deterministic 0..1 seed from the playing track, 0 when idle.
  double _seedFor(MediaItem? item) {
    if (item == null) return 0;
    final key = '${item.title}|${item.artist ?? ''}';
    var hash = 0;
    for (final unit in key.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return (hash % 1000) / 1000.0;
  }

  Color _shift(Color color, double seed, double amount) {
    final hsl = HSLColor.fromColor(color);
    final hue = (hsl.hue + (seed - 0.5) * 2 * amount) % 360;
    return hsl.withHue(hue < 0 ? hue + 360 : hue).toColor();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<MediaItem?>(
      stream: audioHandler.mediaItem,
      builder: (context, snapshot) {
        final seed = _seedFor(snapshot.data);
        return TweenAnimationBuilder<double>(
          tween: Tween<double>(end: seed),
          duration: const Duration(milliseconds: 1200),
          curve: Curves.easeInOut,
          builder: (context, animatedSeed, _) {
            final magenta = _shift(NeonBellColors.primary, animatedSeed, 45);
            final violet = _shift(NeonBellColors.secondary, animatedSeed, 60);
            final volt = _shift(NeonBellColors.tertiary, animatedSeed, 25);
            return AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
                final t = _controller.value * math.pi * 2;
                return DecoratedBox(
                  decoration: const BoxDecoration(
                    color: NeonBellColors.surface,
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _blob(
                        alignment: Alignment(
                          -0.9 + 0.35 * math.sin(t),
                          -1.0 + 0.25 * math.cos(t),
                        ),
                        color: magenta,
                        alpha: 0.42,
                      ),
                      _blob(
                        alignment: Alignment(
                          1.0 + 0.3 * math.cos(t * 0.8),
                          -0.35 + 0.35 * math.sin(t * 0.8),
                        ),
                        color: violet,
                        alpha: 0.38,
                      ),
                      _blob(
                        alignment: Alignment(
                          0.55 * math.sin(t * 0.6 + 2),
                          1.05 + 0.2 * math.cos(t * 0.6),
                        ),
                        color: volt,
                        alpha: 0.14,
                      ),
                      // Scrim: keeps foreground text AA-readable.
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color(0x3307060B),
                              Color(0xB307060B),
                              Color(0xF207060B),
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
