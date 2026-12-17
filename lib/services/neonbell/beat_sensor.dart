// NEONBELL real beat sensor (v7).
//
// Android only: drives the platform Visualizer FFT (see
// MainActivity.kt) through platform channels and exposes real
// bass/mid/high band levels + a kick estimate from the playing
// audio, attached to just_audio's ExoPlayer audio session id
// (global output mix, session 0, only until an id is published).
//
// Permission flow: RECORD_AUDIO is requested at runtime ONLY on
// the first play after install (Hive flag), and only while the
// sensor is enabled. Denial is remembered and never re-prompted
// automatically; toggling [BeatSensor.setEnabled] off -> on is
// the explicit way to ask again. No audio is recorded or stored:
// the native side computes band levels on-device and streams
// four doubles at ~30fps.
//
// Fallback: iOS/desktop/web, permission denied, visualizer
// unavailable, or a zero-signal session (some OEMs return silence
// for session 0) all leave [BeatSensor.active] false and the
// simulated multi-band beat in bass_spectrum.dart drives the
// visuals instead. The user never sees an error for this.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive_ce/hive_ce.dart';

/// One frame of band levels, each 0..1. [isReal] distinguishes
/// measured audio (Android Visualizer) from the simulated beat.
class BeatBands {
  const BeatBands({
    this.bass = 0,
    this.mid = 0,
    this.high = 0,
    this.kick = 0,
    this.isReal = false,
  });

  final double bass;
  final double mid;
  final double high;
  final double kick;
  final bool isReal;

  static const BeatBands silent = BeatBands();

  double get peak {
    var value = bass;
    if (mid > value) value = mid;
    if (high > value) value = high;
    if (kick > value) value = kick;
    return value;
  }

  BeatBands lerpTo(BeatBands other, double t) => BeatBands(
    bass: bass + (other.bass - bass) * t,
    mid: mid + (other.mid - mid) * t,
    high: high + (other.high - high) * t,
    kick: kick + (other.kick - kick) * t,
    isReal: other.isReal,
  );

  @override
  bool operator ==(Object other) =>
      other is BeatBands &&
      other.bass == bass &&
      other.mid == mid &&
      other.high == high &&
      other.kick == kick &&
      other.isReal == isReal;

  @override
  int get hashCode => Object.hash(bass, mid, high, kick, isReal);
}

abstract final class BeatSensor {
  static const MethodChannel _methods = MethodChannel('neonbell/beat_sensor');
  static const EventChannel _events = EventChannel(
    'neonbell/beat_sensor/events',
  );

  static const String _enabledKey = 'beatSensorEnabled';
  static const String _askedKey = 'beatSensorPermissionAsked';

  /// User setting, default ON. Persisted in the Hive settings
  /// box. Turning it off stops the visualizer immediately;
  /// turning it on re-runs the permission/start flow (the one
  /// explicit way to re-ask after a denial).
  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(true);

  /// True while real band levels are flowing. Consumers fall back
  /// to the simulated beat whenever this is false.
  static final ValueNotifier<bool> active = ValueNotifier<bool>(false);

  /// Latest measured bands (raw, unsmoothed; smoothing lives in
  /// bass_spectrum.dart so real and simulated share one feel).
  static final ValueNotifier<BeatBands> bands = ValueNotifier<BeatBands>(
    BeatBands.silent,
  );

  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static bool _attached = false;
  static bool _playing = false;
  static int? _sessionId;
  static bool _starting = false;
  static int? _failedSessionId;
  static DateTime? _zeroSince;
  static StreamSubscription<dynamic>? _eventSubscription;

  static bool _hiveBool(String key, {required bool defaultValue}) {
    try {
      return Hive.box('settings').get(key, defaultValue: defaultValue) as bool;
    } catch (_) {
      return defaultValue;
    }
  }

  static void _hivePut(String key, bool value) {
    try {
      unawaited(Hive.box('settings').put(key, value));
    } catch (_) {
      // Settings box not open yet; the in-memory value still works.
    }
  }

  /// Wire the sensor to playback. Called once from
  /// SimulatedBass.ensureStarted with the handler's playing state
  /// and just_audio's Android audio session id stream.
  static void attach({
    required Stream<bool> playing,
    required Stream<int?> sessionIds,
  }) {
    if (_attached) return;
    _attached = true;
    enabled.value = _hiveBool(_enabledKey, defaultValue: true);
    if (!_supported) return;
    playing.distinct().listen((isPlaying) {
      _playing = isPlaying;
      if (isPlaying) {
        unawaited(_maybeStart());
      } else {
        unawaited(_stop());
      }
    });
    sessionIds.distinct().listen((id) {
      if (id == _sessionId) return;
      _sessionId = id;
      // A new session is a fresh chance after a failed/silent one.
      if (id != null && id != 0) _failedSessionId = null;
      if (_playing && active.value) unawaited(_maybeStart(force: true));
    });
  }

  static void setEnabled(bool value) {
    enabled.value = value;
    _hivePut(_enabledKey, value);
    if (!value) {
      unawaited(_stop());
    } else if (_playing) {
      // Explicit re-enable: allow one fresh permission ask.
      _hivePut(_askedKey, false);
      _failedSessionId = null;
      unawaited(_maybeStart());
    }
  }

  static Future<void> _maybeStart({bool force = false}) async {
    if (!_supported || !enabled.value || !_playing || _starting) return;
    if (active.value && !force) return;
    final sessionId = _sessionId ?? 0;
    if (!force && _failedSessionId == sessionId && sessionId != 0) return;
    _starting = true;
    try {
      var granted = await _methods.invokeMethod<bool>('hasPermission') ?? false;
      if (!granted) {
        if (_hiveBool(_askedKey, defaultValue: false)) return;
        _hivePut(_askedKey, true);
        granted =
            await _methods.invokeMethod<bool>('requestPermission') ?? false;
        if (!granted) return; // denied: simulated beat, no nagging
      }
      if (!_playing || !enabled.value) return;
      _eventSubscription ??= _events.receiveBroadcastStream().listen(
        _onBands,
        onError: (Object _) => unawaited(_fail()),
      );
      final started =
          await _methods.invokeMethod<bool>('start', <String, int>{
            'sessionId': sessionId,
          }) ??
          false;
      if (!started) {
        _failedSessionId = sessionId;
        active.value = false;
        return;
      }
      _zeroSince = null;
      active.value = true;
    } on PlatformException {
      active.value = false;
    } on MissingPluginException {
      active.value = false;
    } finally {
      _starting = false;
    }
  }

  static void _onBands(dynamic event) {
    if (event is! Map) return;
    double read(String key) =>
        ((event[key] as num?)?.toDouble() ?? 0).clamp(0.0, 1.0);
    final next = BeatBands(
      bass: read('bass'),
      mid: read('mid'),
      high: read('high'),
      kick: read('kick'),
      isReal: true,
    );
    bands.value = next;
    // Zero-signal watchdog: some devices return silence for the
    // global mix (session 0) or a stale session. If real levels
    // stay flat while playing, give up on this session and let
    // the simulated beat take over; a new session id retries.
    if (_playing && next.peak < 0.01) {
      _zeroSince ??= DateTime.now();
      if (DateTime.now().difference(_zeroSince!) >
          const Duration(milliseconds: 3500)) {
        _failedSessionId = _sessionId ?? 0;
        unawaited(_stop());
      }
    } else {
      _zeroSince = null;
    }
  }

  static Future<void> _fail() async {
    _failedSessionId = _sessionId ?? 0;
    await _stop();
  }

  static Future<void> _stop() async {
    active.value = false;
    bands.value = BeatBands.silent;
    _zeroSince = null;
    if (!_supported) return;
    try {
      await _methods.invokeMethod<void>('stop');
    } on PlatformException {
      // Native side already gone; simulated beat covers us.
    } on MissingPluginException {
      // Non-Android build without the channel; nothing to stop.
    }
  }

  /// Full teardown (app shutdown / tests). Normal pause uses the
  /// internal stop, which keeps the event subscription for resume.
  static Future<void> dispose() async {
    await _stop();
    await _eventSubscription?.cancel();
    _eventSubscription = null;
  }
}
