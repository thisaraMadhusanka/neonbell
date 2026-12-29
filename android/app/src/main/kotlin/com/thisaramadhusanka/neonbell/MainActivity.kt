package com.thisaramadhusanka.neonbell

import android.Manifest
import android.content.pm.PackageManager
import android.media.audiofx.Virtualizer
import android.media.audiofx.Visualizer
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.core.content.FileProvider
import java.io.File
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.view.WindowCompat
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * NEONBELL beat sensor: Android Visualizer FFT -> bass/mid/high
 * band levels + kick estimate, streamed to Dart at ~30fps.
 *
 * Extends AudioServiceActivity (the documented audio_service
 * pattern; it only overrides provideFlutterEngine to return the
 * shared cached engine). FlutterActivity's delegate calls
 * configureFlutterEngine on every attach, including for that
 * shared engine, so the channels below are registered on the
 * engine Dart actually runs on, and re-registered (capturing the
 * new activity) after recreation.
 *
 * Playback safety (build4 fix): this sensor must never block or
 * break playback.
 *  - All Visualizer create/enable/release work runs on a
 *    dedicated background thread, never the main thread; OEM
 *    Visualizer calls can hang, and a hung sensor thread only
 *    loses the decoration, not the song.
 *  - A start that has not finished within [START_TIMEOUT_MS]
 *    replies false and its token is invalidated, so a late
 *    native success releases itself instead of attaching
 *    behind Dart's back.
 *  - Session 0 (global output mix) is rejected outright; only a
 *    real ExoPlayer session id may be attached to.
 *  - Every entry point catches Throwable and replies with a
 *    plain failure value Dart treats as "use simulated beat".
 *
 * Channels:
 *  - MethodChannel "neonbell/beat_sensor":
 *      hasPermission -> Boolean
 *      requestPermission -> Boolean (runtime RECORD_AUDIO prompt)
 *      start {sessionId: Int} -> Boolean (false = unavailable,
 *          Dart falls back to the simulated beat)
 *      stop -> null
 *  - EventChannel "neonbell/beat_sensor/events":
 *      {bass, mid, high, kick} doubles in 0..1, ~30/s while
 *      running. Dart treats any failure as "use simulated beat".
 */
class MainActivity : AudioServiceActivity() {

  private val mainHandler = Handler(Looper.getMainLooper())

  // Serializes all native Visualizer operations off the main
  // thread. Daemon so a hung OEM call can never keep the
  // process alive.
  private val visualizerExecutor = Executors.newSingleThreadExecutor { runnable ->
    Thread(runnable, "neonbell-visualizer").apply { isDaemon = true }
  }

  @Volatile private var eventSink: EventChannel.EventSink? = null

  // Only touched on visualizerExecutor.
  private var visualizer: Visualizer? = null

  // Incremented (main thread) to invalidate in-flight starts.
  @Volatile private var startToken: Int = 0

  private var permissionResult: MethodChannel.Result? = null

  // NEONBELL 8D spatial effect (Virtualizer on the ExoPlayer
  // session). Main-thread only; every call is guarded so an OEM
  // audio-effect failure can never break playback.
  private var virtualizer: Virtualizer? = null
  private var virtualizerSessionId: Int = 0
  private var lastEmitMs: Long = 0
  private val bandPeaks = doubleArrayOf(0.10, 0.08, 0.06)
  // Kick/onset state (sub-band, pre-normalization; see emitBands).
  private var prevSubMags = DoubleArray(0)
  private var subBaseline: Double = 0.0
  private var subVariance: Double = 0.0
  private var kickEnvelope: Double = 0.0
  private var lastKickMs: Long = 0

  override fun onCreate(savedInstanceState: Bundle?) {
    // Aligns the Flutter view vertically with the window.
    WindowCompat.setDecorFitsSystemWindows(getWindow(), false)

    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
      // Disable the Android splash screen fade out animation to avoid
      // a flicker before the similar frame is drawn in Flutter.
      splashScreen.setOnExitAnimationListener { splashScreenView -> splashScreenView.remove() }
    }

    super.onCreate(savedInstanceState)
  }

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    val messenger = flutterEngine.dartExecutor.binaryMessenger

    MethodChannel(messenger, "neonbell/beat_sensor").setMethodCallHandler { call, result ->
      try {
        when (call.method) {
          "hasPermission" -> result.success(hasRecordPermission())
          "requestPermission" -> requestRecordPermission(result)
          "start" -> startVisualizerAsync(call.argument<Int>("sessionId") ?: 0, result)
          "stop" -> {
            stopVisualizerAsync()
            result.success(null)
          }
          else -> result.notImplemented()
        }
      } catch (t: Throwable) {
        // Never let sensor code throw into the engine.
        try {
          result.success(false)
        } catch (_: Throwable) {
          // Result already replied; nothing more to do.
        }
      }
    }

    // NEONBELL in-app updater: install downloaded release APK.
    MethodChannel(messenger, "neonbell/updater").setMethodCallHandler { call, result ->
      try {
        when (call.method) {
          "canInstall" -> result.success(
            Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
              packageManager.canRequestPackageInstalls(),
          )
          "openInstallSettings" -> {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
              startActivity(
                Intent(
                  Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                  Uri.parse("package:$packageName"),
                ),
              )
            }
            result.success(null)
          }
          "installApk" -> {
            val path = call.argument<String>("path")
            val file = if (path.isNullOrEmpty()) null else File(path)
            if (file == null || !file.exists()) {
              result.success(false)
            } else {
              val uri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                file,
              )
              val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
              }
              startActivity(intent)
              result.success(true)
            }
          }
          else -> result.notImplemented()
        }
      } catch (t: Throwable) {
        try { result.success(false) } catch (_: Throwable) {}
      }
    }

    // NEONBELL 8D: native spatial widening. Dart sweeps the
    // strength slowly; disabling releases the effect entirely.
    MethodChannel(messenger, "neonbell/spatial8d").setMethodCallHandler { call, result ->
      try {
        when (call.method) {
          "setEnabled" -> {
            val enabled = call.argument<Boolean>("enabled") ?: false
            if (!enabled) {
              releaseVirtualizer()
              result.success(true)
            } else {
              val sessionId = call.argument<Int>("sessionId") ?: 0
              val strength = (call.argument<Int>("strength") ?: 700)
                .coerceIn(0, 1000)
              result.success(applyVirtualizer(sessionId, strength))
            }
          }
          else -> result.notImplemented()
        }
      } catch (t: Throwable) {
        try { result.success(false) } catch (_: Throwable) {}
      }
    }

    EventChannel(messenger, "neonbell/beat_sensor/events").setStreamHandler(
      object : EventChannel.StreamHandler {
        override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
          eventSink = events
        }

        override fun onCancel(arguments: Any?) {
          eventSink = null
        }
      },
    )
  }

  override fun onRequestPermissionsResult(
    requestCode: Int,
    permissions: Array<out String>,
    grantResults: IntArray,
  ) {
    try {
      super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    } catch (_: Throwable) {
      // Plugin dispatch failure must not eat our own result.
    }
    if (requestCode == PERMISSION_REQUEST_CODE) {
      val granted = grantResults.isNotEmpty() &&
        grantResults[0] == PackageManager.PERMISSION_GRANTED
      val pending = permissionResult
      permissionResult = null
      try {
        pending?.success(granted)
      } catch (_: Throwable) {
        // Dart side already gave up (timeout); ignore.
      }
    }
  }

  override fun onDestroy() {
    startToken++
    releaseVirtualizer()
    stopVisualizerAsync()
    super.onDestroy()
  }

  private fun applyVirtualizer(sessionId: Int, strength: Int): Boolean {
    if (sessionId == 0) return false
    return try {
      if (virtualizer == null || virtualizerSessionId != sessionId) {
        releaseVirtualizer()
        virtualizer = Virtualizer(0, sessionId)
        virtualizerSessionId = sessionId
      }
      val v = virtualizer ?: return false
      if (!v.strengthSupported) {
        releaseVirtualizer()
        return false
      }
      v.enabled = true
      v.setStrength(strength.toShort())
      true
    } catch (_: Throwable) {
      releaseVirtualizer()
      false
    }
  }

  private fun releaseVirtualizer() {
    try { virtualizer?.enabled = false } catch (_: Throwable) {}
    try { virtualizer?.release() } catch (_: Throwable) {}
    virtualizer = null
    virtualizerSessionId = 0
  }

  private fun hasRecordPermission(): Boolean = try {
    ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) ==
      PackageManager.PERMISSION_GRANTED
  } catch (_: Throwable) {
    false
  }

  private fun requestRecordPermission(result: MethodChannel.Result) {
    if (hasRecordPermission()) {
      result.success(true)
      return
    }
    // A previous prompt still pending (Dart timed out): fail it
    // before replacing, so no Result leaks.
    try {
      permissionResult?.success(false)
    } catch (_: Throwable) {
      // Already replied.
    }
    permissionResult = result
    try {
      ActivityCompat.requestPermissions(
        this,
        arrayOf(Manifest.permission.RECORD_AUDIO),
        PERMISSION_REQUEST_CODE,
      )
    } catch (_: Throwable) {
      permissionResult = null
      result.success(false)
      return
    }
    // Watchdog: if the system never delivers a result (dialog
    // suppressed, activity churn), reply false instead of
    // leaving Dart's future hanging forever.
    mainHandler.postDelayed(
      {
        if (permissionResult === result) {
          permissionResult = null
          try {
            result.success(false)
          } catch (_: Throwable) {
            // Already replied.
          }
        }
      },
      PERMISSION_TIMEOUT_MS,
    )
  }

  /**
   * Starts the Visualizer on the background thread and replies
   * on the main thread. Replies false immediately for session 0
   * or missing permission, and false via watchdog if native
   * creation hangs; a late native success for an invalidated
   * token releases itself.
   */
  private fun startVisualizerAsync(sessionId: Int, result: MethodChannel.Result) {
    if (sessionId == 0 || !hasRecordPermission()) {
      result.success(false)
      return
    }
    val token = ++startToken
    var replied = false
    fun replyOnce(value: Boolean) {
      mainHandler.post {
        if (!replied) {
          replied = true
          try {
            result.success(value)
          } catch (_: Throwable) {
            // Dart side already gave up (timeout); ignore.
          }
        }
      }
    }
    // Watchdog: native creation must not hang Dart (or, via the
    // executor queue, a later stop) indefinitely.
    mainHandler.postDelayed(
      {
        if (!replied) {
          if (startToken == token) startToken++
          replyOnce(false)
        }
      },
      START_TIMEOUT_MS,
    )
    try {
      visualizerExecutor.execute {
        val started = try {
          createVisualizer(sessionId, token)
        } catch (_: Throwable) {
          false
        }
        replyOnce(started && startToken == token)
      }
    } catch (_: Throwable) {
      replyOnce(false)
    }
  }

  /** Runs only on visualizerExecutor. */
  private fun createVisualizer(sessionId: Int, token: Int): Boolean {
    releaseVisualizer()
    if (startToken != token || !hasRecordPermission()) return false
    var viz: Visualizer? = null
    return try {
      viz = Visualizer(sessionId)
      val range = Visualizer.getCaptureSizeRange()
      // 1024: ~21ms window at 48kHz. 2048 smeared kick transients
      // over ~43ms and, at the 20-30Hz capture rate most devices
      // allow, a kick could fall entirely between frames. Bin
      // width ~47Hz still resolves the 28-200Hz bass band.
      viz.captureSize = min(max(1024, range[0]), range[1])
      // Normalized scaling: magnitudes ignore output volume, so
      // the beat still reads at low volume (as-played mode went
      // near-flat under the normalization floor when quiet).
      try {
        viz.scalingMode = Visualizer.SCALING_MODE_NORMALIZED
      } catch (_: Throwable) {
        // Some OEMs reject it; default mode still works.
      }
      // Fastest rate the device allows (often only 20Hz; capping
      // at 30Hz threw away frames on devices that offer 60Hz).
      val rate = Visualizer.getMaxCaptureRate()
      viz.setDataCaptureListener(
        object : Visualizer.OnDataCaptureListener {
          override fun onWaveFormDataCapture(
            visualizer: Visualizer?,
            waveform: ByteArray?,
            samplingRate: Int,
          ) {
            // FFT only.
          }

          override fun onFftDataCapture(
            visualizer: Visualizer?,
            fft: ByteArray?,
            samplingRate: Int,
          ) {
            if (fft != null) emitBands(fft, samplingRate)
          }
        },
        rate,
        false,
        true,
      )
      viz.enabled = true
      if (startToken != token) {
        // Timed out / superseded while creating: do not leave
        // a Visualizer running behind Dart's back.
        try {
          viz.enabled = false
          viz.release()
        } catch (_: Throwable) {
          // Already released.
        }
        return false
      }
      visualizer = viz
      lastEmitMs = 0
      prevSubMags = DoubleArray(0)
      subBaseline = 0.0
      subVariance = 0.0
      kickEnvelope = 0.0
      lastKickMs = 0
      bandPeaks[0] = 0.10
      bandPeaks[1] = 0.08
      bandPeaks[2] = 0.06
      true
    } catch (_: Throwable) {
      // Permission missing, invalid session, or OEM visualizer
      // failure: report unavailable, Dart simulates instead.
      try {
        viz?.release()
      } catch (_: Throwable) {
        // Already released.
      }
      visualizer = null
      false
    }
  }

  private fun stopVisualizerAsync() {
    startToken++
    try {
      visualizerExecutor.execute { releaseVisualizer() }
    } catch (_: Throwable) {
      // Executor gone; process teardown handles the rest.
    }
  }

  /** Runs only on visualizerExecutor. */
  private fun releaseVisualizer() {
    try {
      visualizer?.enabled = false
      visualizer?.release()
    } catch (_: Throwable) {
      // Already released; nothing to clean up.
    }
    visualizer = null
  }

  /**
   * FFT byte layout: [DC, Nyquist, re1, im1, re2, im2, ...] with
   * signed bytes. Bin i sits at i * (sampleRate/2) / bins Hz.
   *
   * Bands: bass 28-200, mid 200-2500, high 2500-12000 Hz, plus a
   * 28-140Hz sub-band used only for kick detection. Level blends
   * mean + peak magnitude (mean alone dilutes a narrow kick/808
   * across the band and sat low/flat), sqrt-compressed, then
   * adaptively normalized per band against a slow-decaying peak
   * with a limited attack, so one loud transient cannot instantly
   * become the ceiling and flatten everything after it.
   *
   * Kick is detected on the RAW sub-band (never the normalized
   * bass, which saturates at 1.0 during a sustained 808 and made
   * onsets invisible): positive spectral flux in the sub bins +
   * level above an adaptive baseline (EMA mean + variance,
   * frozen briefly after each kick so the 808 tail cannot raise
   * the threshold mid-note), 190ms refractory, and an envelope
   * with ~160ms decay so Dart's 60fps smoothing actually reaches
   * the peak between 20-30Hz capture frames. All time constants
   * use the real frame interval, so behaviour is the same at
   * 20Hz and 60Hz capture rates.
   */
  private fun emitBands(fft: ByteArray, samplingRateMilliHz: Int) {
    try {
      val now = SystemClock.uptimeMillis()
      if (now - lastEmitMs < 16) return // hard cap ~60fps
      val dt = if (lastEmitMs == 0L) {
        0.05
      } else {
        min(0.25, max(0.005, (now - lastEmitMs) / 1000.0))
      }
      lastEmitMs = now

      val bins = fft.size / 2
      if (bins < 8 || samplingRateMilliHz <= 0) return
      val nyquist = samplingRateMilliHz / 2000.0 // mHz -> Hz, halved

      var bassSum = 0.0; var bassPeak = 0.0; var bassCount = 0
      var midSum = 0.0; var midPeak = 0.0; var midCount = 0
      var highSum = 0.0; var highPeak = 0.0; var highCount = 0
      var subSum = 0.0; var subPeak = 0.0; var subCount = 0
      val subMags = ArrayList<Double>(8)

      for (i in 1 until bins) {
        val freq = i * nyquist / bins
        if (freq > 12000.0) break
        if (freq < 28.0) continue // rumble/DC leakage, not music
        val magnitude = hypot(fft[2 * i].toDouble(), fft[2 * i + 1].toDouble())
        when {
          freq < 200.0 -> {
            bassSum += magnitude; bassCount++
            if (magnitude > bassPeak) bassPeak = magnitude
            if (freq < 140.0) {
              subSum += magnitude; subCount++
              if (magnitude > subPeak) subPeak = magnitude
              subMags.add(magnitude)
            }
          }
          freq < 2500.0 -> {
            midSum += magnitude; midCount++
            if (magnitude > midPeak) midPeak = magnitude
          }
          else -> {
            highSum += magnitude; highCount++
            if (magnitude > highPeak) highPeak = magnitude
          }
        }
      }

      fun raw(sum: Double, peak: Double, count: Int): Double =
        if (count == 0) {
          0.0
        } else {
          sqrt((0.55 * (sum / count) + 0.45 * peak) / 128.0)
        }
      val floors = doubleArrayOf(0.10, 0.08, 0.06)
      fun norm(value: Double, band: Int): Double {
        val peak = bandPeaks[band]
        bandPeaks[band] = if (value > peak) {
          peak + (value - peak) * 0.5 // limited attack
        } else {
          max(floors[band], peak * kotlin.math.exp(-dt / 7.0))
        }
        return min(1.0, value / max(bandPeaks[band], floors[band]))
      }
      val bass = norm(raw(bassSum, bassPeak, bassCount), 0)
      val mid = norm(raw(midSum, midPeak, midCount), 1)
      val high = norm(raw(highSum, highPeak, highCount), 2)

      // --- Kick / onset on the raw sub-band ---
      val subRaw = raw(subSum, subPeak, subCount)
      var flux = 0.0
      if (prevSubMags.size == subMags.size && subMags.isNotEmpty()) {
        var posDiff = 0.0
        var prevSum = 0.0
        for (i in subMags.indices) {
          val diff = subMags[i] - prevSubMags[i]
          if (diff > 0) posDiff += diff
          prevSum += prevSubMags[i]
        }
        flux = posDiff / (prevSum + 4.0)
      }
      prevSubMags = subMags.toDoubleArray()

      val sinceKickMs = now - lastKickMs
      if (sinceKickMs > 300) {
        // Adaptive sensitivity: slow baseline (tau ~1.4s), frozen
        // for 300ms after a kick so a long 808 cannot train the
        // threshold up and swallow the next hit.
        val alpha = 1.0 - kotlin.math.exp(-dt / 1.4)
        val diff = subRaw - subBaseline
        subBaseline += alpha * diff
        subVariance += alpha * (diff * diff - subVariance)
      }
      val spread = sqrt(max(0.0, subVariance))
      val threshold = subBaseline + max(0.035, 1.1 * spread)
      val strong = subRaw > subBaseline + max(0.07, 2.0 * spread)
      val onset = sinceKickMs >= 190 &&
        subRaw > threshold &&
        subRaw > subBaseline * 1.28 &&
        (flux > 0.18 || strong)
      kickEnvelope *= kotlin.math.exp(-dt / 0.16)
      if (onset) {
        lastKickMs = now
        val strength = min(
          1.0,
          0.45 + (subRaw - threshold) * 3.0 + flux * 0.8,
        )
        if (strength > kickEnvelope) kickEnvelope = strength
      }

      val payload = mapOf(
        "bass" to bass,
        "mid" to mid,
        "high" to high,
        "kick" to min(1.0, kickEnvelope),
      )
      // EventSink must be called on the main thread.
      mainHandler.post {
        try {
          eventSink?.success(payload)
        } catch (_: Throwable) {
          // Sink detached mid-emit; next frame retries.
        }
      }
    } catch (_: Throwable) {
      // A bad FFT frame must never crash the audio callback.
    }
  }

  companion object {
    private const val PERMISSION_REQUEST_CODE = 4711
    private const val START_TIMEOUT_MS = 2500L
    private const val PERMISSION_TIMEOUT_MS = 125000L
  }
}
