// NEONBELL bass spectrum visualizer.
//
// HONESTY: this is a SIMULATED / procedural spectrum. It does not read
// the audio signal — just_audio exposes no PCM/FFT tap, real FFT on
// Android would need the RECORD_AUDIO (microphone) permission, and
// desktop (libmpv) exposes no spectrum at all. Research verdict for v5
// was simulated-by-default on every platform with no permission; real
// Android FFT is a possible later opt-in. The bars are driven by a
// deterministic pseudo-beat (~140 BPM phonk pulse + seeded per-bar
// variation), fast attack / slow release, and only move while music
// is playing. It is decoration, not audio analysis.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart';
import 'package:musify/services/neonbell/dynamic_color.dart';
import 'package:musify/theme/neonbell_tokens.dart';

/// Bass level (0..1) of the simulated spectrum, for artwork glow.
/// Updated by whichever [BassSpectrum] is currently animating.
abstract final class SimulatedBass {
  static final ValueNotifier<double> level = ValueNotifier<double>(0);
}

class BassSpectrum extends StatefulWidget {
  const BassSpectrum({
    super.key,
    this.height = 72,
    this.barCount = 28,
    this.opacity = 1,
    this.seed = 0,
  });

  final double height;
  final int barCount;
  final double opacity;

  /// Seeds per-bar variation so a track looks consistent.
  final int seed;

  @override
  State<BassSpectrum> createState() => _BassSpectrumState();
}

class _BassSpectrumState extends State<BassSpectrum>
    with SingleTickerProviderStateMixin {
  static const double _bpm = 140; // phonk pulse
  static const double _rest = 0.04;

  late final Ticker _ticker;
  late List<double> _values;
  bool _playing = false;
  StreamSubscription<bool>? _playingSubscription;
  Duration _lastElapsed = Duration.zero;
  double _time = 0;
  int _frame = 0;

  @override
  void initState() {
    super.initState();
    _values = List<double>.filled(widget.barCount, _rest);
    _ticker = createTicker(_onTick);
    _playing = audioHandler.playbackState.valueOrNull?.playing ?? false;
    _playingSubscription = audioHandler.playbackStateStream
        .map((state) => state.playing)
        .distinct()
        .listen(_onPlayingChanged);
    if (_playing) _startTicker();
  }

  @override
  void didUpdateWidget(BassSpectrum oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.barCount != widget.barCount) {
      _values = List<double>.filled(widget.barCount, _rest);
    }
  }

  @override
  void dispose() {
    unawaited(_playingSubscription?.cancel());
    _ticker.dispose();
    super.dispose();
  }

  void _onPlayingChanged(bool playing) {
    if (!mounted) return;
    _playing = playing;
    // On pause keep ticking briefly so bars decay to rest, then stop.
    _startTicker();
  }

  void _startTicker() {
    if (!_ticker.isActive) {
      _lastElapsed = Duration.zero;
      _ticker.start();
    }
  }

  bool get _visible {
    if (!mounted) return false;
    if (!TickerMode.valuesOf(context).enabled) return false;
    final route = ModalRoute.of(context);
    return route == null || route.isCurrent;
  }

  void _onTick(Duration elapsed) {
    if (!_visible) {
      _ticker.stop();
      return;
    }
    final dt = _lastElapsed == Duration.zero
        ? 1 / 60
        : (elapsed - _lastElapsed).inMicroseconds / 1e6;
    _lastElapsed = elapsed;
    if (dt <= 0 || dt > 0.25) return;
    _time += dt;

    final beat = _time * _bpm / 60;
    final beatIndex = beat.floor();
    final beatPhase = beat - beatIndex;
    // Kick envelope: sharp hit on the beat, exponential decay.
    final kick = math.exp(-beatPhase * 5.5);
    // Cowbell-ish offbeat spike halfway between beats.
    final offPhase = (beat + 0.5) % 1;
    final cowbell = math.exp(-offPhase * 9);

    var bassSum = 0.0;
    var allRest = true;
    for (var i = 0; i < widget.barCount; i++) {
      final f = i / widget.barCount; // 0 = sub-bass, 1 = highs
      final double target;
      if (!_playing) {
        target = _rest;
      } else {
        // Deterministic pseudo-random per bar per beat.
        final hash = math.sin(
          (widget.seed + 1) * 12.9898 + i * 78.233 + beatIndex * 37.719,
        );
        final noise = (hash - hash.floorToDouble()).abs();
        final lowWeight = math.pow(1 - f, 1.6).toDouble();
        final midWeight = math.exp(-math.pow(f - 0.45, 2) / 0.04);
        final highWeight = f * f;
        target =
            (_rest +
                    kick * (0.25 + 0.75 * lowWeight) * (0.7 + 0.3 * noise) +
                    cowbell * midWeight * (0.35 + 0.45 * noise) +
                    highWeight * 0.22 * noise * (0.4 + 0.6 * kick))
                .clamp(_rest, 1.0);
      }
      // Fast attack, slow release (frame-rate independent-ish).
      final rate = target > _values[i] ? 18.0 : 5.5;
      _values[i] += (target - _values[i]) * (1 - math.exp(-rate * dt));
      if (_values[i] > _rest + 0.01) allRest = false;
      if (i < 6) bassSum += _values[i];
    }
    SimulatedBass.level.value = (bassSum / 6).clamp(0.0, 1.0);

    if (!_playing && allRest) {
      _ticker.stop();
      SimulatedBass.level.value = 0;
    }
    _frame++;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    // Resume after this route becomes current again (ticker stops
    // while covered; the distinct playing stream won't re-emit).
    if (_playing && !_ticker.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _playing) _startTicker();
      });
    }
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: 'Simulated bass visualizer',
      child: SizedBox(
        height: widget.height,
        child: DynamicAccentBuilder(
          builder: (context, accent) => RepaintBoundary(
            child: CustomPaint(
              size: Size.infinite,
              painter: _SpectrumPainter(
                values: reduceMotion
                    ? List<double>.filled(widget.barCount, 0.18)
                    : _values,
                accent: accent,
                opacity: widget.opacity,
                revision: _frame,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SpectrumPainter extends CustomPainter {
  _SpectrumPainter({
    required this.values,
    required this.accent,
    required this.opacity,
    required this.revision,
  });

  final List<double> values;
  final Color accent;
  final double opacity;
  final int revision;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty || size.width <= 0 || size.height <= 0) return;
    const gap = 3.0;
    final barWidth = (size.width - gap * (values.length - 1)) / values.length;
    if (barWidth <= 0) return;
    final radius = Radius.circular(barWidth / 2);

    for (var i = 0; i < values.length; i++) {
      final v = values[i].clamp(0.0, 1.0);
      final barHeight = math.max<double>(3, v * size.height);
      final x = i * (barWidth + gap);
      final rect = Rect.fromLTWH(
        x,
        size.height - barHeight,
        barWidth,
        barHeight,
      );
      final rrect = RRect.fromRectAndRadius(rect, radius);
      // Glow under strong (mostly bass) bars.
      if (v > 0.45) {
        canvas.drawRRect(
          rrect,
          Paint()
            ..color = accent.withValues(alpha: 0.35 * opacity * v)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
        );
      }
      final gradient = LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [
          accent.withValues(alpha: 0.9 * opacity),
          NeonBellColors.secondary.withValues(alpha: 0.9 * opacity),
          // Volt only at the very top of near-max bars (active peaks).
          (v > 0.85 ? NeonBellColors.tertiary : Colors.white).withValues(
            alpha: 0.95 * opacity,
          ),
        ],
        stops: const [0, 0.65, 1],
      );
      canvas.drawRRect(rrect, Paint()..shader = gradient.createShader(rect));
    }
  }

  @override
  bool shouldRepaint(_SpectrumPainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.accent != accent ||
      oldDelegate.opacity != opacity ||
      oldDelegate.revision != revision;
}
