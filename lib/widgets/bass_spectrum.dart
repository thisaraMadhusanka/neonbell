// NEONBELL simulated bass level (v6: spectrum bars removed).
//
// HONESTY: this is a SIMULATED / procedural beat level. It does not
// read the audio signal — just_audio exposes no PCM/FFT tap, real
// FFT on Android would need the RECORD_AUDIO (microphone)
// permission, and desktop (libmpv) exposes no spectrum at all. The
// level is a deterministic pseudo-beat (~140 BPM phonk pulse +
// seeded per-beat variation), fast attack / slow release, moving
// only while music is playing. It drives the background beam pulse
// and the artwork glow. It is decoration, not audio analysis.
//
// The v5 bar visualizer widget was removed in v6; only the level
// source remains, as a lightweight engine with a single ticker that
// runs while playing (plus a short decay after pause).

import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart';

abstract final class SimulatedBass {
  /// Simulated bass level, 0..1. Updated while playing; decays to
  /// 0 after pause, then the engine ticker stops.
  static final ValueNotifier<double> level = ValueNotifier<double>(0);

  /// Whether playback is currently playing (mirrors the handler).
  static final ValueNotifier<bool> playing = ValueNotifier<bool>(false);

  static const double _bpm = 140; // phonk pulse

  static bool _started = false;
  static Ticker? _ticker;
  static Duration _lastElapsed = Duration.zero;
  static double _time = 0;
  static double _smoothed = 0;
  static int _seed = 0;

  /// Start following playback. Idempotent; call from any widget
  /// that consumes [level] (the background does). Must be called
  /// after the audio handler exists (i.e. after app start).
  static void ensureStarted() {
    if (_started) return;
    _started = true;
    _ticker = Ticker(_onTick);
    playing.value = audioHandler.playbackState.valueOrNull?.playing ?? false;
    audioHandler.playbackStateStream
        .map((state) => state.playing)
        .distinct()
        .listen(_onPlayingChanged);
    audioHandler.mediaItem.map((item) => item?.id).distinct().listen((id) {
      // Restart the pulse with the track; seed per track so the
      // variation pattern is consistent for a song.
      _time = 0;
      _seed = id?.hashCode ?? 0;
    });
    if (playing.value) _startTicker();
  }

  static void _onPlayingChanged(bool isPlaying) {
    playing.value = isPlaying;
    // On pause keep ticking briefly so the level decays to rest.
    _startTicker();
  }

  static void _startTicker() {
    final ticker = _ticker;
    if (ticker != null && !ticker.isActive) {
      _lastElapsed = Duration.zero;
      ticker.start();
    }
  }

  static void _onTick(Duration elapsed) {
    final dt = _lastElapsed == Duration.zero
        ? 1 / 60
        : (elapsed - _lastElapsed).inMicroseconds / 1e6;
    _lastElapsed = elapsed;
    if (dt <= 0 || dt > 0.25) return;

    final double target;
    if (!playing.value) {
      target = 0;
    } else {
      _time += dt;
      final beat = _time * _bpm / 60;
      final beatIndex = beat.floor();
      final beatPhase = beat - beatIndex;
      // Kick envelope: sharp hit on the beat, exponential decay.
      final kick = math.exp(-beatPhase * 5.5);
      // Cowbell-ish offbeat spike halfway between beats.
      final cowbell = math.exp(-((beat + 0.5) % 1) * 9);
      // Deterministic per-beat variation so the pulse is not flat.
      final hash = math.sin((_seed + 1) * 12.9898 + beatIndex * 37.719);
      final noise = (hash - hash.floorToDouble()).abs();
      target = (0.14 + kick * 0.72 * (0.82 + 0.18 * noise) + cowbell * 0.28)
          .clamp(0.0, 1.0);
    }

    // Fast attack, slow release (frame-rate independent-ish).
    final rate = target > _smoothed ? 22.0 : 7.0;
    _smoothed += (target - _smoothed) * (1 - math.exp(-rate * dt));
    if ((_smoothed - level.value).abs() > 0.002) {
      level.value = _smoothed.clamp(0.0, 1.0);
    }

    if (!playing.value && _smoothed < 0.01) {
      _smoothed = 0;
      level.value = 0;
      _ticker?.stop();
    }
  }
}
