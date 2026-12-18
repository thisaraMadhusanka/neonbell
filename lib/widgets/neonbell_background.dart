// NEONBELL animated background (v7, reference aurora composition).
//
// Fixed composition, modelled on the user's reference image: deep
// black top-left and bottom-right corners, dark saturated washes
// top-right and along the bottom, ONE bright wide diagonal beam
// rising from lower-left to mid-right (~-28 degrees) with a pale
// hot core, a darker saturated ridge above it and a faint
// secondary beam lower-right. Very soft edges, no hard lines,
// overall dark and moody.
//
// The SHAPE never changes — only the colour does. The palette
// comes from the playing song's cover (DynamicAccent); idle /
// loading / monochrome covers get the same composition in neon
// blue. Palette changes lerp over ~800ms.
//
// Spectrum shake light, multi-band and multi-colour: band levels
// come from the real Android Visualizer sensor when available,
// else (setting ON only) the simulated multi-band beat (see
// bass_spectrum.dart / beat_sensor.dart). Beat light sensor OFF
// = one static frame, no pulse, live on toggle. Band -> colour mapping, all hues from the
// cover palette so the composition stays single-family:
//   bass/kick -> accent (gradient[0]): main beam + pale core +
//     bottom wash; drives brightness, width swell and shake.
//   mid -> secondary (gradient[1]): ridge above the main beam +
//     top-right wash, hue shifting +-~17 degrees with mid energy.
//   high -> tertiary (gradient[2]): faint lower-right beam +
//     bottom-right pool, hue shifting +-~21 degrees with energy.
// Pulse amplitude (main beam):
// brightness factor = 0.55 + 0.60 * pulse, where pulse is the
// shaped level (SimulatedBass.pulseOf). At a kick peak (pulse ~
// 0.94) beams render at ~1.11x their base alpha (clamped to 1);
// between kicks (pulse ~ 0.06) they fall to ~0.58x — roughly a 2x
// brightness swing per beat, plus up to +20% width (+32% core)
// and ~10px of travel along the beam normal. Pause decays the
// level to 0 and the frame settles still at the 0.55 floor.
//
// Performance contract:
// - One painter, blurred stroked paths + gradient fills only.
// - Paint objects are reused; beam paths are cached per size.
// - Repaints capped at ~30fps while playing; the child subtree is
//   never rebuilt per frame (repaint listenable + RepaintBoundary).
// - Ticker stops when paused and settled (bass decayed, colour
//   transition done), when the route is covered, and in inactive
//   navigation branches (TickerMode mutes createTicker tickers).
// - Reduced motion gets one composed static frame, no pulse.

import 'dart:math' as math;
import 'dart:ui' show BlurStyle, MaskFilter, PointMode;

import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';
import 'package:musify/services/neonbell/beat_sensor.dart';
import 'package:musify/services/neonbell/dynamic_color.dart';
import 'package:musify/theme/neonbell_tokens.dart';
import 'package:musify/widgets/bass_spectrum.dart';
import 'package:musify/widgets/neonbell_background_image.dart';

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
  Duration _lastElapsed = Duration.zero;
  double _sinceRepaint = 0;
  bool _routeCurrent = true;
  bool _reduceMotion = false;

  DynamicPalette get _currentPalette => _transition >= 1
      ? _to
      : _from.lerpTo(_to, Curves.easeInOut.transform(_transition));

  bool get _settled =>
      // Paused OR beat light OFF: once the level has decayed
      // and any colour transition finished, the frame is
      // static and the ticker can stop even mid-song.
      (!SimulatedBass.playing.value || !BeatSensor.enabled.value) &&
      _transition >= 1 &&
      SimulatedBass.level.value <= 0.01;

  @override
  void initState() {
    super.initState();
    SimulatedBass.ensureStarted();
    _from = _to = DynamicAccent.instance.palette.value;
    _ticker = createTicker(_onTick);
    DynamicAccent.instance.palette.addListener(_onPaletteChanged);
    SimulatedBass.playing.addListener(_onPlayingChanged);
    BeatSensor.enabled.addListener(_onBeatEnabledChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    SimulatedBass.ensureStarted(); // retry if handler was late
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _routeCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    _syncTicker();
    _pingRepaint();
  }

  @override
  void dispose() {
    DynamicAccent.instance.palette.removeListener(_onPaletteChanged);
    SimulatedBass.playing.removeListener(_onPlayingChanged);
    BeatSensor.enabled.removeListener(_onBeatEnabledChanged);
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

  void _onBeatEnabledChanged() {
    // OFF: keep repainting while the level decays, then settle
    // static. ON mid-song: restart the pulse immediately.
    _syncTicker();
    _pingRepaint();
  }

  void _syncTicker() {
    // Keep ticking after pause until the bass level has decayed
    // and any colour transition finished, so the frame settles
    // still instead of freezing mid-pulse.
    final shouldRun = !_reduceMotion && _routeCurrent && !_settled;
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

    if (_transition < 1) {
      _transition = math.min(1, _transition + dt / 0.8);
      if (_transition >= 1) _from = _to;
    }

    // Ambient backdrop: ~30fps repaint is plenty and halves the
    // fill cost versus the display rate.
    _sinceRepaint += dt;
    if (_sinceRepaint >= 1 / 30 || _settled) {
      _sinceRepaint = 0;
      _pingRepaint();
    }
    if (_settled) _ticker.stop();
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
              child: AnimatedBuilder(
                animation: _repaint,
                builder: (context, _) => _buildImageLayer(),
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }

  /// Exact user reference image, hue-rotated from its red base
  /// to the cover accent hue (idle = blue), brightness/scale
  /// shaking with the bass. Cover-fit crops correctly on wide
  /// desktop windows. Falls back to the aurora painter if the
  /// embedded image ever fails to decode.
  Widget _buildImageLayer() {
    final palette = _currentPalette;
    final accentHue = HSLColor.fromColor(palette.accent).hue;
    final bands = _reduceMotion
        ? const BeatBands(bass: 0.35, mid: 0.3, high: 0.25, kick: 0.2)
        : SimulatedBass.bands.value;
    final pulse = SimulatedBass.pulseOf(math.max(bands.bass, bands.kick));
    final brightness = 0.70 + 0.58 * pulse;
    final shake = _normal * (pulse * pulse * 14 - 3);
    return Stack(
      fit: StackFit.expand,
      children: [
        Transform.translate(
          offset: shake,
          child: Transform.scale(
            scale: 1.05 + 0.05 * pulse,
            child: ColorFiltered(
              colorFilter: ColorFilter.matrix(
                _hueBrightnessMatrix(
                  accentHue - neonBellBackgroundBaseHue,
                  brightness,
                ),
              ),
              child: Image.memory(
                neonBellBackgroundBytes(),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (context, error, stack) => CustomPaint(
                  painter: _AuroraBeamPainter(
                    palette: () => _currentPalette,
                    bands: () => bands,
                    repaint: _repaint,
                  ),
                  size: Size.infinite,
                ),
              ),
            ),
          ),
        ),
        // Scrim for text contrast over the bright beam.
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0x33000000),
                Color(0x17000000),
                Color(0x1F000000),
                Color(0x66000000),
              ],
              stops: [0, 0.30, 0.65, 1],
            ),
          ),
        ),
      ],
    );
  }
}

/// 4x5 colour matrix: hue rotation by [degrees] then RGB
/// brightness multiply. Standard SVG feColorMatrix hueRotate.
List<double> _hueBrightnessMatrix(double degrees, double brightness) {
  final rad = degrees * math.pi / 180;
  final cosA = math.cos(rad);
  final sinA = math.sin(rad);
  final b = brightness;
  return <double>[
    b * (0.213 + cosA * 0.787 - sinA * 0.213),
    b * (0.715 - cosA * 0.715 - sinA * 0.715),
    b * (0.072 - cosA * 0.072 + sinA * 0.928),
    0,
    0,
    b * (0.213 - cosA * 0.213 + sinA * 0.143),
    b * (0.715 + cosA * 0.285 + sinA * 0.140),
    b * (0.072 - cosA * 0.072 - sinA * 0.283),
    0,
    0,
    b * (0.213 - cosA * 0.213 - sinA * 0.787),
    b * (0.715 - cosA * 0.715 + sinA * 0.715),
    b * (0.072 + cosA * 0.928 + sinA * 0.072),
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ];
}

/// Beam axis: rises left-to-right at ~-28 degrees, as in the
/// reference. [_normal] points down-right, perpendicular to it.
const double _beamAngle = -28 * math.pi / 180;
final Offset _dir = Offset(math.cos(_beamAngle), math.sin(_beamAngle));
final Offset _normal = Offset(-math.sin(_beamAngle), math.cos(_beamAngle));

class _AuroraBeamPainter extends CustomPainter {
  _AuroraBeamPainter({
    required this.palette,
    required this.bands,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final DynamicPalette Function() palette;
  final BeatBands Function() bands;

  // Reused paint objects (mutated per layer, never reallocated
  // per frame beyond shader/mask-filter value objects).
  final Paint _fill = Paint();
  final Paint _stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;

  // Geometry cache, rebuilt only when the size changes.
  Size? _geoSize;
  late Path _mainPath;
  late Path _corePath;
  late Path _ridgePath;
  late Path _secondaryPath;
  late Offset _mainStart;
  late Offset _mainEnd;
  List<Offset>? _grainPoints;

  void _ensureGeometry(Size size) {
    if (_geoSize == size) return;
    _geoSize = size;
    final w = size.width;
    final h = size.height;
    final u = math.min(w, h);
    final diag = math.sqrt(w * w + h * h);

    // Main beam through (0.52w, 0.56h): enters the left edge at
    // ~0.69h and exits the right at ~0.43h in portrait, matching
    // the reference. Gentle lift toward the right end (the
    // reference beam bends up into a knot at mid-right).
    final centre = Offset(w * 0.52, h * 0.56);
    final half = diag * 0.72;
    _mainStart = centre - _dir * half;
    _mainEnd = centre + _dir * half;
    _mainPath = _beamPath(centre, half, <double>[
      0.010,
      0.020,
      0,
      -0.030,
      -0.065,
    ], u);
    // Pale core sits slightly below the beam centre line and
    // tapers out before the right edge (axis-gradient fade).
    _corePath = _beamPath(centre + _normal * (u * 0.035), half, <double>[
      0.010,
      0.020,
      0,
      -0.030,
      -0.065,
    ], u);
    // Darker saturated ridge above the main beam.
    _ridgePath = _beamPath(centre - _normal * (u * 0.54), half, <double>[
      0.03,
      0.01,
      -0.02,
      -0.05,
      -0.09,
    ], u);
    // Faint secondary beam, lower right.
    _secondaryPath = _beamPath(
      Offset(w * 0.80, h * 0.86),
      diag * 0.42,
      <double>[0.02, 0, -0.02, -0.04, -0.06],
      u,
    );

    // Deterministic fine grain to break gradient banding on OLED.
    // Grain density scales with area so wide/desktop windows
    // don't look sparse (700 on a phone, capped for perf).
    final grainCount = (700 * (w * h) / (400 * 800)).clamp(700, 2600).round();
    _grainPoints = List<Offset>.generate(grainCount, (i) {
      final hx = math.sin(i * 127.1) * 43758.5453;
      final hy = math.sin(i * 311.7) * 12543.1234;
      return Offset(
        (hx - hx.floorToDouble()) * w,
        (hy - hy.floorToDouble()) * h,
      );
    });
  }

  /// Smooth path along the beam axis through [centre], with
  /// perpendicular offsets (fractions of [u]) at s = -1..1.
  Path _beamPath(Offset centre, double half, List<double> offsets, double u) {
    final points = <Offset>[
      for (var i = 0; i < offsets.length; i++)
        centre +
            _dir * (half * (i / (offsets.length - 1) * 2 - 1)) +
            _normal * (offsets[i] * u),
    ];
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length - 1; i++) {
      final mid = (points[i] + points[i + 1]) / 2;
      path.quadraticBezierTo(points[i].dx, points[i].dy, mid.dx, mid.dy);
    }
    path.lineTo(points.last.dx, points.last.dy);
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    _ensureGeometry(size);
    final colors = palette().gradientColors;
    final accent = colors.first;
    final secondary = colors.length > 1 ? colors[1] : accent;
    final tertiary = colors.length > 2 ? colors[2] : secondary;
    final bandLevels = bands();
    final pulse = SimulatedBass.pulseOf(
      math.max(bandLevels.bass, bandLevels.kick),
    );
    final midPulse = SimulatedBass.pulseOf(bandLevels.mid);
    final highPulse = SimulatedBass.pulseOf(bandLevels.high);
    // Brightness factors: main beam 0.55 at rest -> ~1.11 on a
    // kick peak; mid/high layers swing a little wider around a
    // lower floor so colour energy reads between kicks.
    final pf = 0.55 + 0.60 * pulse;
    final pfMid = 0.42 + 0.78 * midPulse;
    final pfHigh = 0.38 + 0.85 * highPulse;
    final rect = Offset.zero & size;
    final u = math.min(size.width, size.height);

    _paintBase(canvas, rect, accent);
    _paintWashes(
      canvas,
      size,
      accent,
      secondary,
      tertiary,
      pf,
      pfMid,
      pfHigh,
      pulse,
      midPulse,
      highPulse,
      u,
    );

    // Beam layers shake together: smooth travel along the beam
    // normal, driven by the already-smoothed bass level (fast
    // attack, slow release — no jitter). ~10px peak-to-rest.
    final shake = _normal * (pulse * pulse * 10 - 2);
    canvas
      ..save()
      ..translate(shake.dx, shake.dy);
    _paintBeams(
      canvas,
      accent,
      secondary,
      tertiary,
      pf,
      pfMid,
      pfHigh,
      pulse,
      midPulse,
      highPulse,
      u,
    );
    canvas.restore();

    _paintCorners(canvas, size, u);
    _paintScrim(canvas, rect);
    _paintGrain(canvas);
  }

  Color _tone(
    Color color,
    double lightness, [
    double? saturation,
    double hueShift = 0,
  ]) {
    final hsl = HSLColor.fromColor(color);
    return hsl
        .withHue((hsl.hue + hueShift) % 360)
        .withLightness(lightness.clamp(0.0, 1.0))
        .withSaturation((saturation ?? hsl.saturation).clamp(0.0, 1.0))
        .toColor();
  }

  void _paintBase(Canvas canvas, Rect rect, Color accent) {
    // Near-black base with a whisper of the cover hue at the top;
    // corners are pushed to true black later.
    _fill.shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        _tone(accent, 0.045, 0.55),
        NeonBellColors.surface,
        const Color(0xFF030207),
      ],
      stops: const [0, 0.5, 1],
    ).createShader(rect);
    canvas.drawRect(rect, _fill);
    _fill.shader = null;
  }

  void _wash(
    Canvas canvas,
    Offset center,
    double radius,
    Color color,
    double alpha,
  ) {
    final bounds = Rect.fromCircle(center: center, radius: radius);
    _fill.shader = RadialGradient(
      colors: [
        color.withValues(alpha: alpha.clamp(0.0, 1.0)),
        color.withValues(alpha: (alpha * 0.45).clamp(0.0, 1.0)),
        color.withValues(alpha: 0),
      ],
      stops: const [0, 0.55, 1],
    ).createShader(bounds);
    canvas.drawCircle(center, radius, _fill);
    _fill.shader = null;
  }

  void _paintWashes(
    Canvas canvas,
    Size size,
    Color accent,
    Color secondary,
    Color tertiary,
    double pf,
    double pfMid,
    double pfHigh,
    double pulse,
    double midPulse,
    double highPulse,
    double u,
  ) {
    final w = size.width;
    final h = size.height;
    final swell = 1 + 0.06 * pulse;
    // Dark saturated wash, top-right (reference: maroon mass).
    _wash(
      canvas,
      Offset(w * 0.96, -h * 0.04),
      u * 1.25 * swell,
      _tone(secondary, 0.24, null, (midPulse - 0.3) * 24),
      0.62 * pfMid,
    );
    _wash(
      canvas,
      Offset(w * 0.74, h * 0.16),
      u * 0.85 * swell,
      _tone(accent, 0.28),
      0.42 * pf,
    );
    // Bottom glow, centre-left, plus a dimmer pool bottom-right.
    _wash(
      canvas,
      Offset(w * 0.36, h * 1.05),
      u * 0.90 * swell,
      _tone(accent, 0.38),
      0.60 * pf,
    );
    _wash(
      canvas,
      Offset(w * 0.88, h * 0.94),
      u * 0.72 * swell,
      _tone(tertiary, 0.26, null, (highPulse - 0.3) * 30),
      0.36 * pfHigh,
    );
  }

  void _beamStroke(
    Canvas canvas,
    Path path, {
    required double width,
    required double blur,
    required Color color,
    required double alpha,
    List<double>? axisStops,
    List<double>? axisAlphas,
  }) {
    _stroke
      ..strokeWidth = width
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur);
    if (axisStops != null && axisAlphas != null) {
      _stroke.shader = LinearGradient(
        colors: [
          for (final a in axisAlphas)
            color.withValues(alpha: (alpha * a).clamp(0.0, 1.0)),
        ],
        stops: axisStops,
      ).createShader(Rect.fromPoints(_mainStart, _mainEnd));
    } else {
      _stroke
        ..shader = null
        ..color = color.withValues(alpha: alpha.clamp(0.0, 1.0));
    }
    canvas.drawPath(path, _stroke);
    _stroke
      ..shader = null
      ..maskFilter = null;
  }

  void _paintBeams(
    Canvas canvas,
    Color accent,
    Color secondary,
    Color tertiary,
    double pf,
    double pfMid,
    double pfHigh,
    double pulse,
    double midPulse,
    double highPulse,
    double u,
  ) {
    final swell = 1 + 0.20 * pulse;
    // Darker saturated ridge above the main beam, fading in from
    // the left so the top-left corner stays black.
    _beamStroke(
      canvas,
      _ridgePath,
      width: u * 0.36 * (1 + 0.16 * midPulse),
      blur: u * 0.13,
      color: _tone(secondary, 0.32, null, (midPulse - 0.3) * 24),
      alpha: 0.55 * pfMid,
      axisStops: const [0, 0.30, 0.75, 1],
      axisAlphas: const [0, 0.75, 1, 0.85],
    );
    // Faint secondary beam, lower right.
    _beamStroke(
      canvas,
      _secondaryPath,
      width: u * 0.17 * (1 + 0.24 * highPulse),
      blur: u * 0.065,
      color: _tone(tertiary, 0.38, null, (highPulse - 0.3) * 30),
      alpha: 0.44 * pfHigh,
      axisStops: const [0, 0.35, 1],
      axisAlphas: const [0, 1, 0.7],
    );
    // Main beam: wide saturated halo -> body -> bright band ->
    // pale hot core. Widths/blur are large fractions of the short
    // screen edge, giving the reference's soft aurora falloff.
    _beamStroke(
      canvas,
      _mainPath,
      width: u * 0.64 * swell,
      blur: u * 0.17,
      color: _tone(accent, 0.40),
      alpha: 0.50 * pf,
    );
    _beamStroke(
      canvas,
      _mainPath,
      width: u * 0.42 * swell,
      blur: u * 0.105,
      color: _tone(accent, 0.50),
      alpha: 0.72 * pf,
    );
    _beamStroke(
      canvas,
      _mainPath,
      width: u * 0.25 * swell,
      blur: u * 0.058,
      color: _tone(accent, 0.60),
      alpha: 0.85 * pf,
    );
    // Pale core (light coral in the reference): lightness lifted
    // and saturation eased, brightest left-of-centre, tapering
    // out toward the right edge. Swells hardest on the kick and
    // brightens with it.
    final coreHsl = HSLColor.fromColor(accent);
    _beamStroke(
      canvas,
      _corePath,
      width: u * 0.115 * (1 + 0.32 * pulse),
      blur: u * 0.030,
      color: _tone(
        accent,
        0.72 + 0.09 * pulse,
        coreHsl.saturation * 0.72,
        pulse * 6,
      ),
      alpha: 0.92 * pf,
      axisStops: const [0, 0.22, 0.58, 0.82, 1],
      axisAlphas: const [0.55, 1, 1, 0.35, 0],
    );
  }

  void _paintCorners(Canvas canvas, Size size, double u) {
    // Deep black corners over the washes/beams, as in the
    // reference: top-left and bottom-right strongest, a smaller
    // pocket bottom-left.
    void corner(Offset center, double radius, double alpha) {
      final bounds = Rect.fromCircle(center: center, radius: radius);
      _fill.shader = RadialGradient(
        colors: [
          Colors.black.withValues(alpha: alpha),
          Colors.black.withValues(alpha: alpha * 0.55),
          Colors.black.withValues(alpha: 0),
        ],
        stops: const [0, 0.55, 1],
      ).createShader(bounds);
      canvas.drawCircle(center, radius, _fill);
      _fill.shader = null;
    }

    corner(Offset(-size.width * 0.06, -size.height * 0.05), u * 0.92, 0.94);
    corner(Offset(size.width * 1.06, size.height * 1.06), u * 1.0, 0.96);
    corner(Offset(-size.width * 0.08, size.height * 1.07), u * 0.58, 0.82);
  }

  void _paintScrim(Canvas canvas, Rect rect) {
    // Subtle scrim for text contrast, budgeted so it does not
    // wash the beams out: light through the middle where the
    // beam lives, deeper at the very top (app bar) and bottom
    // (navigation / player controls).
    _fill.shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Colors.black.withValues(alpha: 0.20),
        Colors.black.withValues(alpha: 0.09),
        Colors.black.withValues(alpha: 0.12),
        Colors.black.withValues(alpha: 0.40),
      ],
      stops: const [0, 0.30, 0.65, 1],
    ).createShader(rect);
    canvas.drawRect(rect, _fill);
    _fill.shader = null;
  }

  void _paintGrain(Canvas canvas) {
    final points = _grainPoints;
    if (points == null) return;
    _fill
      ..shader = null
      ..color = Colors.white.withValues(alpha: 0.025)
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round;
    canvas.drawPoints(PointMode.points, points, _fill);
  }

  @override
  bool shouldRepaint(_AuroraBeamPainter oldDelegate) => true;
}
