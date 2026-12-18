// NEONBELL beat levels (v7: real Android sensor + multi-band
// simulated fallback).
//
// Two sources, one output ([SimulatedBass.bands] / [level]):
//
// 1. REAL (Android, permission granted): BeatSensor streams
//    measured bass/mid/high/kick from the Android Visualizer FFT
//    of the playing audio. See beat_sensor.dart for the
//    permission flow and fallbacks.
// 2. SIMULATED (sensor enabled but iOS/desktop/web, permission
//    denied, or sensor unavailable): a deterministic procedural
//    multi-band beat —
//    kick on the beat (bass), cowbell offbeat + groove (mid),
//    hat pattern (high) at ~140 BPM with seeded per-beat
//    variation. This does NOT read the audio signal; it is
//    decoration and is never presented as a real visualizer.
//
// Both sources pass through the same fast-attack / slow-release
// smoothing, so the background shake light and artwork glow feel
// identical whichever source is live. Levels move only while
// playing AND the Beat light sensor setting is ON; turning it
// OFF decays every level to still (static background/glow, no
// simulated fallback), and turning it back ON resumes live.

import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart';
import 'package:musify/services/audio_service.dart' as handler_service;
import 'package:musify/services/neonbell/beat_sensor.dart';

export 'package:musify/services/neonbell/beat_sensor.dart' show BeatBands;

abstract final class SimulatedBass {
  /// Smoothed multi-band levels driving the spectrum glow.
  /// [BeatBands.isReal] tells whether the audio is being measured
  /// (Android Visualizer) or simulated.
  static final ValueNotifier<BeatBands> bands = ValueNotifier<BeatBands>(
    BeatBands.silent,
  );

  /// Single bass/kick level, 0..1, kept for existing consumers
  /// (artwork glow, background settle check). Decays to 0 after
  /// pause, then the engine ticker stops.
  static final ValueNotifier<double> level = ValueNotifier<double>(0);

  /// Whether playback is currently playing (mirrors the handler).
  static final ValueNotifier<bool> playing = ValueNotifier<bool>(false);

  /// Shared pulse shaping for visual consumers (background beams,
  /// artwork glow) so every surface shakes in sync: expands the
  /// top of the range so kick peaks read clearly while the trough
  /// between beats stays low. pulseOf(0.1) ~ 0.06, pulseOf(0.95)
  /// ~ 0.94.
  static double pulseOf(double level) =>
      math.pow(level.clamp(0.0, 1.0), 1.25).toDouble();

  static const double _bpm = 140; // phonk pulse

  static bool _started = false;
  static Ticker? _ticker;
  static Duration _lastElapsed = Duration.zero;
  static double _time = 0;
  static BeatBands _smoothed = BeatBands.silent;
  static int _seed = 0;

  /// Start following playback. Idempotent; call from any widget
  /// that consumes [bands]/[level] (the background does). Must be
  /// called after the audio handler exists (i.e. after app start).
  static void ensureStarted() {
    if (_started) return;
    // Background may mount before the audio handler exists
    // (tests/previews); stay silent and retry on next mount.
    late final handler_service.MusifyAudioHandler handler;
    try {
      handler = audioHandler;
    } on Object {
      return;
    }
    _started = true;
    _ticker = Ticker(_onTick);
    // Live toggle: OFF must decay to static even mid-song, ON
    // must resume the pulse without waiting for a track change
    // (the ticker stops once settled, so restart it here).
    BeatSensor.enabled.addListener(_onBeatEnabledChanged);
    // Only ACTUALLY playing counts: raw `playing` is true while
    // loading/buffering (screenshot: pulse over spinner), so gate
    // on ready state too. Buffering/paused/loading decay to still.
    bool audible(PlaybackState state) =>
        state.playing &&
        state.processingState == AudioProcessingState.ready;
    final initial = handler.playbackState.valueOrNull;
    playing.value = initial != null && audible(initial);
    handler.playbackStateStream
        .map(audible)
        .distinct()
        .listen(_onPlayingChanged);
    // Restart the simulated pulse with the track; seed per track
    // so the variation pattern is consistent for a song.
    // ignore: cascade_invocations
    handler.mediaItem.map((item) => item?.id).distinct().listen((id) {
      _time = 0;
      _seed = id?.hashCode ?? 0;
    });
    // Real beat sensor (Android Visualizer). It asks for
    // RECORD_AUDIO only on first play and silently stays inactive
    // everywhere else; while the setting is ON the simulated
    // beat below covers the gap, while OFF nothing pulses.
    // Playback safety: feed it playing+buffering/ready (buffering
    // flaps on slow networks must not reset the start timer) — the raw
    // `playing` flag is true while a song is still loading, and
    // the permission prompt / Visualizer attach must never
    // compete with starting playback (BeatSensor additionally
    // waits 4s of continuous ready playback).
    BeatSensor.attach(
      playing: handler.playbackStateStream
          .map(
            (state) =>
                state.playing &&
                state.processingState == AudioProcessingState.ready,
          )
          .distinct(),
      sessionIds: handler.audioPlayer.androidAudioSessionIdStream,
      initialPlaying: playing.value,
    );
    // Seed the current session id too: the stream may not replay
    // to this late listener, and without an id the Visualizer
    // never attaches (simulated beat forever).
    BeatSensor.seedSessionId(handler.audioPlayer.androidAudioSessionId);
    if (playing.value) _startTicker();
  }

  static void _onBeatEnabledChanged() {
    // Either direction needs frames: decay to still when
    // switched off, pulse again when switched on mid-song.
    _startTicker();
  }

  static void _onPlayingChanged(bool isPlaying) {
    playing.value = isPlaying;
    // On pause keep ticking briefly so the levels decay to rest.
    _startTicker();
  }

  static void _startTicker() {
    final ticker = _ticker;
    if (ticker != null && !ticker.isActive) {
      _lastElapsed = Duration.zero;
      ticker.start();
    }
  }

  /// Procedural multi-band target for the current beat phase.
  static BeatBands _simulatedTarget(double dt) {
    _time += dt;
    final beat = _time * _bpm / 60;
    final beatIndex = beat.floor();
    final beatPhase = beat - beatIndex;
    double variation(int salt) {
      final hash = math.sin((_seed + salt) * 12.9898 + beatIndex * 37.719);
      return (hash - hash.floorToDouble()).abs();
    }

    // Bass: kick on every beat, sharp hit, fast decay, low floor
    // so the shake light pumps with wide dynamic range.
    final kickEnv = math.exp(-beatPhase * 6.5);
    final bass = 0.06 + kickEnv * 0.80 * (0.84 + 0.16 * variation(1));
    // Mid: cowbell offbeat spike + a slower groove swell.
    final cowbell = math.exp(-((beat + 0.5) % 1) * 10);
    final groove = 0.5 + 0.5 * math.sin(beat * math.pi / 2 + variation(2) * 3);
    final mid =
        0.10 + cowbell * 0.55 * (0.8 + 0.2 * variation(3)) + groove * 0.22;
    // High: hat ticks on 8ths, brighter on offbeats.
    final eighth = (beat * 2) % 1;
    final hat = math.exp(-eighth * 14);
    final high =
        0.08 +
        hat * (beatPhase > 0.5 ? 0.62 : 0.42) * (0.8 + 0.2 * variation(4));
    return BeatBands(
      bass: bass.clamp(0.0, 1.0),
      mid: mid.clamp(0.0, 1.0),
      high: high.clamp(0.0, 1.0),
      kick: (kickEnv * (0.84 + 0.16 * variation(1))).clamp(0.0, 1.0),
    );
  }

  static void _onTick(Duration elapsed) {
    final dt = _lastElapsed == Duration.zero
        ? 1 / 60
        : (elapsed - _lastElapsed).inMicroseconds / 1e6;
    _lastElapsed = elapsed;
    if (dt <= 0 || dt > 0.25) return;

    final BeatBands target;
    final live = playing.value && BeatSensor.enabled.value;
    if (!live) {
      // Paused/buffering, or Beat light sensor OFF: no real and
      // no simulated pulse — levels decay to a static frame.
      target = BeatBands.silent;
    } else if (BeatSensor.active.value) {
      // Keep the simulated phase warm while real levels drive,
      // so a fallback handover mid-song does not jump phase.
      _time += dt;
      target = BeatSensor.bands.value;
    } else {
      target = _simulatedTarget(dt);
    }

    // Fast attack, slow release per band (frame-rate
    // independent). Real frames arrive at only 20-30Hz, so the
    // attack must nearly reach a kick peak within one capture
    // interval: at the old 26/s a one-frame kick only reached
    // ~55% before the next frame replaced it (pulse felt weak /
    // off-beat). Real attack 38-48/s reaches ~85-95% in 33ms;
    // the native kick envelope (~160ms decay) holds the peak
    // long enough for this to land. Simulated targets update
    // every frame, so they keep the gentler 26/s. Release:
    // kick falls faster (distinct pulse, no smear into the next
    // beat), high fastest (hat sparkle), and everything decays
    // quickly to still when paused/OFF.
    double smooth(
      double current,
      double goal,
      double attack,
      double release,
    ) {
      final rate = goal > current ? attack : release;
      return current + (goal - current) * (1 - math.exp(-rate * dt));
    }

    final real = target.isReal;
    _smoothed = BeatBands(
      bass: smooth(
        _smoothed.bass,
        target.bass,
        real ? 38 : 26,
        live ? 6.5 : 14,
      ),
      mid: smooth(_smoothed.mid, target.mid, real ? 34 : 26, live ? 7 : 14),
      high: smooth(
        _smoothed.high,
        target.high,
        real ? 40 : 26,
        live ? 10 : 14,
      ),
      kick: smooth(
        _smoothed.kick,
        target.kick,
        real ? 48 : 26,
        live ? (real ? 9 : 6) : 14,
      ),
      isReal: target.isReal,
    );
    if ((_smoothed.peak - bands.value.peak).abs() > 0.002 ||
        _smoothed.isReal != bands.value.isReal) {
      bands.value = _smoothed;
    }
    final nextLevel = math.max(_smoothed.bass, _smoothed.kick * 0.95);
    if ((nextLevel - level.value).abs() > 0.002) {
      level.value = nextLevel.clamp(0.0, 1.0);
    }

    if ((!playing.value || !BeatSensor.enabled.value) &&
        _smoothed.peak < 0.01) {
      _smoothed = BeatBands.silent;
      bands.value = BeatBands.silent;
      level.value = 0;
      _ticker?.stop();
    }
  }
}
