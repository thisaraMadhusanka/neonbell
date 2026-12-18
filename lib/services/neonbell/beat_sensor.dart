// NEONBELL real beat sensor (v7).
//
// Android only: drives the platform Visualizer FFT (see
// MainActivity.kt) through platform channels and exposes real
// bass/mid/high band levels + a kick estimate from the playing
// audio, attached to just_audio's ExoPlayer audio session id.
// Session 0 (global output mix) is NEVER used: until a real
// session id is published the simulated beat drives the visuals.
//
// Playback safety (build4 "songs not playing" fix): the sensor
// must never compete with starting a song. [attach]'s playing
// stream only reports true once the player is playing AND in
// the ready (buffered) state, and even then the permission
// prompt / Visualizer attach wait a further [_startDelay] of
// continuous playback. Every platform-channel call is
// timeout-guarded and every failure is silent.
//
// Permission flow: RECORD_AUDIO is requested at runtime ONLY on
// the first play after install (Hive flag), and only while the
// sensor is enabled. Denial is remembered and never re-prompted
// automatically; toggling [BeatSensor.setEnabled] off -> on is
// the explicit way to ask again. No audio is recorded or stored:
// the native side computes band levels on-device and streams
// four doubles at ~30fps.
//
// Fallback (setting ON only): iOS/desktop/web, permission
// denied, visualizer unavailable, no real session id yet, or a
// zero-signal session all leave [BeatSensor.active] false and
// the simulated multi-band beat in bass_spectrum.dart drives
// the visuals instead. Setting OFF means no beat light at all:
// bass_spectrum decays to still and the background is static.
// The user never sees an error for this.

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
  static const String _askedKey = 'beatSensorPermissionAskedV2';
  static const String _legacyAskedKey = 'beatSensorPermissionAsked';

  /// User setting, default ON. Persisted in the Hive settings
  /// box. Turning it off stops the visualizer immediately AND
  /// silences the simulated fallback (consumers in
  /// bass_spectrum/neonbell_background listen to this and decay
  /// to a static frame); turning it on re-runs the
  /// permission/start flow (the one explicit way to re-ask
  /// after a denial) and resumes the pulse live.
  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(true);

  /// True while real band levels are flowing. Consumers fall
  /// back to the simulated beat only while [enabled] is true.
  static final ValueNotifier<bool> active = ValueNotifier<bool>(false);

  /// Latest measured bands (raw, unsmoothed; smoothing lives in
  /// bass_spectrum.dart so real and simulated share one feel).
  static final ValueNotifier<BeatBands> bands = ValueNotifier<BeatBands>(
    BeatBands.silent,
  );

  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Continuous ready+playing time required before the permission
  /// prompt or Visualizer attach may happen, so neither can
  /// interrupt a song that is still loading/buffering.
  static const Duration _startDelay = Duration(milliseconds: 1500);

  /// Grace period before stopping after playback leaves the
  /// ready+playing state, so a brief rebuffer does not churn the
  /// Visualizer (detach/reattach) mid-song. A real pause still
  /// stops the sensor, just a few seconds later.
  static const Duration _stopGrace = Duration(seconds: 6);

  static bool _attached = false;

  /// True only while playing AND buffered (ready); see [attach].
  static bool _playing = false;
  static DateTime? _playingSince;
  static int? _sessionId;
  static int? _activeSessionId;
  static bool _starting = false;
  static int? _failedSessionId;
  static DateTime? _failedAt;
  static DateTime? _zeroSince;
  static DateTime? _lastFrameAt;
  static Timer? _startTimer;
  static Timer? _stopTimer;
  static Timer? _retryTimer;
  static Timer? _frameWatchdog;

  /// A failed/silent session is retried after this cooldown
  /// instead of being blacklisted for the session's lifetime:
  /// ExoPlayer's session id usually survives track changes, so
  /// a permanent blacklist (e.g. from a quiet intro tripping the
  /// zero-signal watchdog) killed the real sensor until restart.
  static const Duration _retryCooldown = Duration(seconds: 12);

  static bool get _failedCoolingDown =>
      _failedSessionId != null &&
      _failedSessionId == _sessionId &&
      _failedAt != null &&
      DateTime.now().difference(_failedAt!) < _retryCooldown;

  static void _markFailed(int? sessionId) {
    _failedSessionId = sessionId;
    _failedAt = DateTime.now();
    _retryTimer?.cancel();
    _retryTimer = Timer(_retryCooldown, () {
      _failedSessionId = null;
      _failedAt = null;
      if (_playing) _scheduleStart();
    });
  }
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
  /// SimulatedBass.ensureStarted. [playing] must report true only
  /// while the player is playing AND buffered (ready) — the raw
  /// audio_service `playing` flag is also true while a song is
  /// still loading, and prompting/attaching then can stall the
  /// very playback the sensor decorates.
  static void attach({
    required Stream<bool> playing,
    required Stream<int?> sessionIds,
    bool initialPlaying = false,
  }) {
    if (_attached) return;
    _attached = true;
    enabled.value = _hiveBool(_enabledKey, defaultValue: true);
    // Migration: build 4 set the legacy asked flag BEFORE the
    // prompt, so a never-shown prompt burned the only automatic
    // ask forever (permission never appeared for the user).
    // The v2 key starts unset, giving one fresh ask; clear the
    // legacy flag so it can never gate anything again.
    try {
      final box = Hive.box('settings');
      if (box.get(_legacyAskedKey) != null) {
        unawaited(box.delete(_legacyAskedKey));
      }
    } catch (_) {}
    if (!_supported) return;
    // Seed the current state: the handler's playback-state
    // broadcast stream does not replay to late listeners, so
    // attaching mid-song could otherwise miss "playing" until
    // the next state change.
    if (initialPlaying) {
      _playing = true;
      _playingSince = DateTime.now();
      _scheduleStart();
    }
    playing.distinct().listen((isPlaying) {
      _playing = isPlaying;
      if (isPlaying) {
        _playingSince ??= DateTime.now();
        _stopTimer?.cancel();
        _stopTimer = null;
        _scheduleStart();
      } else {
        // Loading/buffering/paused: cancel any pending prompt or
        // attach immediately. An already-running sensor gets a
        // grace period so rebuffering does not churn it.
        _playingSince = null;
        _startTimer?.cancel();
        _startTimer = null;
        if (active.value) {
          _stopTimer?.cancel();
          _stopTimer = Timer(_stopGrace, () {
            if (!_playing) unawaited(_stop());
          });
        }
      }
    });
    sessionIds.distinct().listen(seedSessionId);
  }

  /// Record the current ExoPlayer session id. The stream does
  /// not reliably replay to a late listener, so bass_spectrum
  /// also seeds the one-shot `androidAudioSessionId` future at
  /// attach time; without this, attaching mid-song could wait
  /// forever for a session change that never comes. A new real
  /// session is a fresh chance after a failed/silent one.
  /// Session 0 (global mix) is never attached to.
  static void seedSessionId(int? id) {
    if (id == _sessionId) return;
    _sessionId = id;
    if (id != null && id != 0 && _failedSessionId != id) {
      _failedSessionId = null;
      _failedAt = null;
    }
    if (_playing) _scheduleStart();
  }

  static void setEnabled(bool value) {
    enabled.value = value;
    _hivePut(_enabledKey, value);
    if (!value) {
      _startTimer?.cancel();
      _startTimer = null;
      _stopTimer?.cancel();
      _stopTimer = null;
      unawaited(_stop());
    } else {
      // Explicit re-enable: allow one fresh permission ask on
      // the next ready playback, whether or not a song is
      // playing right now (previously the reset only happened
      // while playing, so toggling in Settings while paused
      // never re-asked). The start still waits for
      // [_startDelay] of ready playback.
      _hivePut(_askedKey, false);
      _failedSessionId = null;
      _failedAt = null;
      // Explicit user action in Settings: ask RIGHT NOW, even
      // while paused. Previously this only reset the flag and
      // waited for 4s of ready playback, so toggling appeared
      // to do nothing and the prompt never came.
      unawaited(requestPermissionNow());
      if (_playing) _scheduleStart();
    }
  }

  /// Ask for RECORD_AUDIO immediately (Settings toggle ON).
  /// Returns granted. Marks the v2 asked flag only after the
  /// prompt returns. Safe on unsupported platforms.
  static Future<bool> requestPermissionNow() async {
    if (!_supported) return false;
    try {
      var granted =
          await _methods
              .invokeMethod<bool>('hasPermission')
              .timeout(const Duration(seconds: 2)) ??
          false;
      if (granted) return true;
      granted =
          await _methods
              .invokeMethod<bool>('requestPermission')
              .timeout(const Duration(seconds: 120)) ??
          false;
      _hivePut(_askedKey, true);
      debugPrint('NEONBELL beat sensor permission granted: $granted');
      if (granted && _playing) _scheduleStart();
      return granted;
    } on Object catch (e) {
      debugPrint('NEONBELL beat sensor permission error: $e');
      return false;
    }
  }

  /// Schedules [_maybeStart] for when playback has been
  /// continuously ready+playing for [_startDelay]. Safe to call
  /// repeatedly; only the latest schedule survives.
  static void _scheduleStart() {
    if (!_supported || !enabled.value || !_playing) return;
    final sessionId = _sessionId;
    if (sessionId != null && sessionId != 0) {
      if (active.value && _activeSessionId == sessionId) return;
      if (_failedCoolingDown) return;
    }
    // No real session id yet: still schedule, so the one-time
    // permission prompt appears on first ready play even if the
    // session-id stream is slow/broken. _maybeStart only
    // ATTACHES the Visualizer to a real session id.
    _startTimer?.cancel();
    final since = _playingSince ?? DateTime.now();
    final remaining = _startDelay - DateTime.now().difference(since);
    _startTimer = Timer(
      remaining.isNegative ? Duration.zero : remaining,
      () => unawaited(_maybeStart()),
    );
  }

  static Future<void> _maybeStart() async {
    if (!_supported || !enabled.value || !_playing || _starting) return;
    final sessionId = _sessionId;
    if (sessionId != null && sessionId != 0) {
      if (active.value && _activeSessionId == sessionId) return;
      if (_failedCoolingDown) return;
    }
    // The full ready+playing delay must have elapsed; a timer
    // scheduled before a pause/skip must not prompt early.
    final since = _playingSince;
    if (since == null || DateTime.now().difference(since) < _startDelay) {
      _scheduleStart();
      return;
    }
    bool stillCurrent() => _playing && enabled.value && _sessionId == sessionId;
    _starting = true;
    try {
      var granted =
          await _methods
              .invokeMethod<bool>('hasPermission')
              .timeout(const Duration(seconds: 2)) ??
          false;
      if (!granted) {
        if (_hiveBool(_askedKey, defaultValue: false)) return;
        granted =
            await _methods
                .invokeMethod<bool>('requestPermission')
                .timeout(const Duration(seconds: 120)) ??
            false;
        // Mark asked only AFTER the prompt actually returned a
        // result (grant or denial). Previously the flag was set
        // before invoking, so a failed/hung/never-shown prompt
        // burned the one automatic ask forever. A throw/timeout
        // above leaves the flag unset and the next ready play
        // asks again; _starting prevents concurrent prompts.
        _hivePut(_askedKey, true);
        if (!granted) return; // denied: simulated beat, no nagging
      }
      if (!_playing || !enabled.value) return;
      // Never attach to session 0 (global output mix): on some
      // OEMs that errors or silences the output path. The
      // permission prompt above deliberately does not wait for
      // a session id, but the Visualizer attach does; the
      // session-id listener reschedules when a real id arrives.
      if (sessionId == null || sessionId == 0) return;
      if (!stillCurrent()) return;
      _eventSubscription ??= _events.receiveBroadcastStream().listen(
        _onBands,
        onError: (Object _) => unawaited(_fail()),
      );
      final started =
          await _methods
              .invokeMethod<bool>('start', <String, int>{
                'sessionId': sessionId,
              })
              .timeout(const Duration(seconds: 3)) ??
          false;
      if (!started) {
        _markFailed(sessionId);
        if (_activeSessionId == sessionId) {
          _activeSessionId = null;
          active.value = false;
        }
        return;
      }
      if (!stillCurrent()) {
        // Playback moved on while attaching; do not leave a
        // Visualizer running against a stale session.
        unawaited(_stop());
        return;
      }
      _activeSessionId = sessionId;
      _zeroSince = null;
      _lastFrameAt = DateTime.now();
      active.value = true;
      _armFrameWatchdog();
    } on Object {
      // PlatformException, MissingPluginException, timeout, or
      // anything else: silent fallback to the simulated beat.
      // Playback is never affected by this sensor.
      _markFailed(sessionId);
      if (_activeSessionId == sessionId) {
        _activeSessionId = null;
        active.value = false;
      }
    } finally {
      _starting = false;
    }
  }

  /// If the Visualizer reports started but no FFT frames ever
  /// arrive (some OEM/session combos), [active] would suppress
  /// the simulated beat and the light would sit dead. Give up
  /// after 3s without a frame; the retry cooldown re-attaches.
  static void _armFrameWatchdog() {
    _frameWatchdog?.cancel();
    _frameWatchdog = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!active.value) return;
      final last = _lastFrameAt;
      if (last != null &&
          DateTime.now().difference(last) > const Duration(seconds: 3)) {
        unawaited(_fail());
      }
    });
  }

  static void _onBands(dynamic event) {
    if (event is! Map) return;
    _lastFrameAt = DateTime.now();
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
    // Zero-signal watchdog: some devices return silence for a
    // stale session. If real levels stay flat while playing,
    // give up on the attached session and let the simulated
    // beat take over; a new session id retries. Guarded to the
    // attached session so stale frames cannot blacklist a newer
    // session that has not attached yet.
    if (_playing &&
        _activeSessionId != null &&
        _activeSessionId == _sessionId &&
        next.peak < 0.008) {
      _zeroSince ??= DateTime.now();
      // 6s, not 3.5s: a quiet intro/breakdown is not a dead
      // session, and giving up now only costs a 12s-cooldown
      // retry, not the whole session.
      if (DateTime.now().difference(_zeroSince!) >
          const Duration(seconds: 6)) {
        _markFailed(_activeSessionId);
        unawaited(_stop());
      }
    } else {
      _zeroSince = null;
    }
  }

  static Future<void> _fail() async {
    _markFailed(_activeSessionId ?? _sessionId);
    await _stop();
  }

  static Future<void> _stop() async {
    _startTimer?.cancel();
    _startTimer = null;
    _stopTimer?.cancel();
    _stopTimer = null;
    _frameWatchdog?.cancel();
    _frameWatchdog = null;
    active.value = false;
    _activeSessionId = null;
    bands.value = BeatBands.silent;
    _zeroSince = null;
    if (!_supported) return;
    try {
      await _methods
          .invokeMethod<void>('stop')
          .timeout(const Duration(seconds: 2));
    } on Object {
      // Native side already gone, timed out, or no channel on
      // this platform; simulated beat covers us either way.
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
