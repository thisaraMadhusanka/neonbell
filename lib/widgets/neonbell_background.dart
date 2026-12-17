// NEONBELL animated background (v6, AKUTO-style aurora beams).
//
// Deep near-black base with diagonal sweeping neon light beams and
// aurora gradient washes in the playing song's extracted cover
// colours (DynamicAccent palette; idle/loading = neon blue). Beam
// intensity/width pulse with the simulated bass level (honest
// simulation — see bass_spectrum.dart). A scrim + vignette keep
// white text readable over the brightest beam (contrast budgeted
// at the brightest frame, not the average).
//
// Performance contract (ambient-background mechanism, adapted to
// Flutter CustomPainter — no web shader code):
// - One painter, gradient fills only (no blur mask filters).
// - Repaints at ~30fps while playing; the child subtree is never
//   rebuilt per frame (repaint listenable + RepaintBoundary).
// - Pauses when playback pauses (after the colour transition and
//   bass decay settle), when the route is covered, and in inactive
//   navigation branches (TickerMode). Reduced motion gets one
//   composed static frame.
// - Palette changes lerp over ~800ms inside the painter.

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';
import 'package:musify/services/neonbell/dynamic_color.dart';
import 'package:musify/theme/neonbell_tokens.dart';
import 'package:musify/widgets/bass_spectrum.dart';

class NeonBellBackground extends StatefulWidget {
  const NeonBellBackground({super.key, required this.child});

  final Widget child;

  @override
  State<NeonBellBackground> createState() => _NeonBellBackgroundState();
}

class _NeonBellBackgroundState extends State<NeonBellBackground>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<int> _repaint = ValueNotifier<int>(0);

  DynamicPalette _from = DynamicPalette.idle;
  DynamicPalette _to = DynamicPalette.idle;
  double _transition = 1;
  // Start at a composed phase so the paused/reduced-motion frame
  // already has beams swept across the screen, not parked at zero.
  double _phaseSeconds = 7.3;
  Duration _lastElapsed = Duration.zero;
  double _sinceRepaint = 0;
  bool _routeCurrent = true;
  bool _reduceMotion = false;

  DynamicPalette get _currentPalette => _transition >= 1
      ? _to
      : _from.lerpTo(_to, Curves.easeInOut.transform(_transition));

  @override
  void initState() {
    super.initState();
    SimulatedBass.ensureStarted();
    _from = _to = DynamicAccent.instance.palette.value;
    _ticker = createTicker(_onTick);
    DynamicAccent.instance.palette.addListener(_onPaletteChanged);
    SimulatedBass.playing.addListener(_onPlayingChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _routeCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    _syncTicker();
    _pingRepaint();
  }

  @override
  void dispose() {
    DynamicAccent.instance.palette.removeListener(_onPaletteChanged);
    SimulatedBass.playing.removeListener(_onPlayingChanged);
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  void _onPaletteChanged() {
    final next = DynamicAccent.instance.palette.value;
    if (next == _to) return;
    if (_reduceMotion) {
      _from = _to = next;
      _transition = 1;
      _pingRepaint();
      return;
    }
    _from = _currentPalette;
    _to = next;
    _transition = 0;
    _syncTicker();
  }

  void _onPlayingChanged() => _syncTicker();

  void _syncTicker() {
    final shouldRun =
        !_reduceMotion &&
        _routeCurrent &&
        (SimulatedBass.playing.value || _transition < 1);
    if (shouldRun && !_ticker.isActive) {
      _lastElapsed = Duration.zero;
      _ticker.start();
    } else if (!shouldRun && _ticker.isActive) {
      _ticker.stop();
      _pingRepaint();
    }
  }

  void _onTick(Duration elapsed) {
    final dt = _lastElapsed == Duration.zero
        ? 1 / 60
        : (elapsed - _lastElapsed).inMicroseconds / 1e6;
    _lastElapsed = elapsed;
    if (dt <= 0 || dt > 0.25) return;

    if (SimulatedBass.playing.value) _phaseSeconds += dt;
    if (_transition < 1) {
      _transition = math.min(1, _transition + dt / 0.8);
      if (_transition >= 1) _from = _to;
    }

    // Ambient backdrop: ~30fps repaint is plenty and halves the
    // fill cost versus the display rate.
    _sinceRepaint += dt;
    final settled = !SimulatedBass.playing.value && _transition >= 1;
    if (_sinceRepaint >= 1 / 30 || settled) {
      _sinceRepaint = 0;
      _pingRepaint();
    }
    if (settled) _ticker.stop();
  }

  void _pingRepaint() => _repaint.value++;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: ExcludeSemantics(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _AuroraBeamPainter(
                  palette: () => _currentPalette,
                  phase: () => _phaseSeconds,
                  // Reduced motion: fixed composed intensity, no pulse.
                  bass: () => _reduceMotion ? 0.35 : SimulatedBass.level.value,
                  repaint: _repaint,
                ),
                size: Size.infinite,
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

/// One diagonal beam: centre offset/width as fractions of screen
/// width, palette colour index, base alpha, drift speed/offset.
typedef _Beam = ({
  double x,
  double width,
  int color,
  double alpha,
  double speed,
  double offset,
  bool core,
});

const List<_Beam> _beams = <_Beam>[
  (
    x: -0.52,
    width: 0.40,
    color: 0,
    alpha: 0.30,
    speed: 0.8,
    offset: 0.0,
    core: false,
  ),
  (
    x: -0.30,
    width: 0.15,
    color: 1,
    alpha: 0.44,
    speed: 1.1,
    offset: 1.7,
    core: true,
  ),
  (
    x: -0.10,
    width: 0.50,
    color: 0,
    alpha: 0.24,
    speed: 0.6,
    offset: 3.1,
    core: false,
  ),
  (
    x: 0.10,
    width: 0.10,
    color: 2,
    alpha: 0.50,
    speed: 1.3,
    offset: 0.6,
    core: true,
  ),
  (
    x: 0.32,
    width: 0.30,
    color: 1,
    alpha: 0.34,
    speed: 0.9,
    offset: 2.4,
    core: false,
  ),
  (
    x: 0.55,
    width: 0.18,
    color: 2,
    alpha: 0.40,
    speed: 1.0,
    offset: 4.2,
    core: false,
  ),
];

class _AuroraBeamPainter extends CustomPainter {
  _AuroraBeamPainter({
    required this.palette,
    required this.phase,
    required this.bass,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final DynamicPalette Function() palette;
  final double Function() phase;
  final double Function() bass;

  List<Offset>? _grainPoints;
  Size? _grainSize;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final colors = palette().gradientColors;
    final t = phase();
    final b = bass().clamp(0.0, 1.0);
    final rect = Offset.zero & size;
    final maxDim = math.max(size.width, size.height);

    _paintBase(canvas, rect, colors.first);
    _paintWashes(canvas, size, colors, t, b, maxDim);
    _paintBeams(canvas, size, colors, t, b);
    _paintScrimAndVignette(canvas, rect, maxDim);
    _paintGrain(canvas, size);
  }

  void _paintBase(Canvas canvas, Rect rect, Color accent) {
    final hsl = HSLColor.fromColor(accent);
    final deep = hsl
        .withLightness(0.055)
        .withSaturation(hsl.saturation.clamp(0.3, 0.7))
        .toColor();
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [deep, NeonBellColors.surface, const Color(0xFF040308)],
          stops: const [0, 0.55, 1],
        ).createShader(rect),
    );
  }

  void _paintWashes(
    Canvas canvas,
    Size size,
    List<Color> colors,
    double t,
    double b,
    double maxDim,
  ) {
    final washes =
        <({Offset center, double radius, Color color, double alpha})>[
          (
            center: Offset(
              size.width * (0.20 + 0.07 * math.sin(t * 0.13)),
              size.height * (0.14 + 0.05 * math.cos(t * 0.11)),
            ),
            radius: maxDim * (0.58 + 0.10 * b),
            color: colors[0],
            alpha: 0.34 + 0.18 * b,
          ),
          (
            center: Offset(
              size.width * (0.86 + 0.06 * math.cos(t * 0.10)),
              size.height * (0.30 + 0.06 * math.sin(t * 0.12 + 2)),
            ),
            radius: maxDim * (0.52 + 0.09 * b),
            color: colors[1 % colors.length],
            alpha: 0.28 + 0.15 * b,
          ),
          (
            center: Offset(
              size.width * (0.55 + 0.08 * math.sin(t * 0.08 + 4)),
              size.height * 1.02,
            ),
            radius: maxDim * (0.55 + 0.08 * b),
            color: colors[2 % colors.length],
            alpha: 0.16 + 0.10 * b,
          ),
        ];
    for (final wash in washes) {
      final bounds = Rect.fromCircle(center: wash.center, radius: wash.radius);
      canvas.drawCircle(
        wash.center,
        wash.radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              wash.color.withValues(alpha: wash.alpha),
              wash.color.withValues(alpha: wash.alpha * 0.45),
              wash.color.withValues(alpha: 0),
            ],
            stops: const [0, 0.55, 1],
          ).createShader(bounds),
      );
    }
  }

  void _paintBeams(
    Canvas canvas,
    Size size,
    List<Color> colors,
    double t,
    double b,
  ) {
    final diag = math.sqrt(size.width * size.width + size.height * size.height);
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..rotate(-0.42); // diagonal sweep, ~24 degrees
    for (final beam in _beams) {
      final color = colors[beam.color % colors.length];
      final drift = math.sin(t * 0.16 * beam.speed + beam.offset) * 26;
      final centreX = beam.x * size.width + drift;
      final width = beam.width * size.width * (1 + 0.16 * b);
      final alpha = (beam.alpha * (0.58 + 0.50 * b)).clamp(0.0, 0.56);
      final beamRect = Rect.fromLTWH(
        centreX - width / 2,
        -diag * 0.62,
        width,
        diag * 1.24,
      );
      canvas.drawRect(
        beamRect,
        Paint()
          ..shader = LinearGradient(
            colors: [
              color.withValues(alpha: 0),
              color.withValues(alpha: alpha * 0.55),
              color.withValues(alpha: alpha),
              color.withValues(alpha: alpha * 0.55),
              color.withValues(alpha: 0),
            ],
            stops: const [0, 0.32, 0.5, 0.68, 1],
          ).createShader(beamRect),
      );
      if (beam.core) {
        // Thin bright neon-tube core inside the soft beam.
        final hsl = HSLColor.fromColor(color);
        final coreColor = hsl.withLightness(0.72).toColor();
        final coreWidth = math.max<double>(4, width * 0.10);
        final coreRect = Rect.fromLTWH(
          centreX - coreWidth / 2,
          -diag * 0.62,
          coreWidth,
          diag * 1.24,
        );
        final coreAlpha = (alpha * 1.45).clamp(0.0, 0.80);
        canvas.drawRect(
          coreRect,
          Paint()
            ..shader = LinearGradient(
              colors: [
                coreColor.withValues(alpha: 0),
                coreColor.withValues(alpha: coreAlpha),
                coreColor.withValues(alpha: 0),
              ],
              stops: const [0, 0.5, 1],
            ).createShader(coreRect),
        );
      }
    }
    canvas.restore();
  }

  void _paintScrimAndVignette(Canvas canvas, Rect rect, double maxDim) {
    // Scrim budgeted for the brightest beam overlap so white body
    // text stays AA-readable; vignette darkens the edges.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.22),
            Colors.black.withValues(alpha: 0.48),
            Colors.black.withValues(alpha: 0.70),
          ],
          stops: const [0, 0.5, 1],
        ).createShader(rect),
    );
    // ignore: cascade_invocations
    canvas.drawRect(
      rect,
      Paint()
        ..shader =
            RadialGradient(
              colors: [
                Colors.transparent,
                Colors.black.withValues(alpha: 0.52),
              ],
              stops: const [0.55, 1],
            ).createShader(
              Rect.fromCircle(center: rect.center, radius: maxDim * 0.72),
            ),
    );
  }

  void _paintGrain(Canvas canvas, Size size) {
    // Deterministic fine grain to break gradient banding on OLED.
    if (_grainSize != size || _grainPoints == null) {
      _grainSize = size;
      _grainPoints = List<Offset>.generate(700, (i) {
        final hx = math.sin(i * 127.1) * 43758.5453;
        final hy = math.sin(i * 311.7) * 12543.1234;
        return Offset(
          (hx - hx.floorToDouble()) * size.width,
          (hy - hy.floorToDouble()) * size.height,
        );
      });
    }
    canvas.drawPoints(
      ui.PointMode.points,
      _grainPoints!,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.03)
        ..strokeWidth = 1.1
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_AuroraBeamPainter oldDelegate) => true;
}
