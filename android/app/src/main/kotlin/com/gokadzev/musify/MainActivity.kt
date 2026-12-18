package com.gokadzev.musify

import android.Manifest
import android.content.pm.PackageManager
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
  private var lastEmitMs: Long = 0
  private var bassAverage: Double = 0.0
  private var prevBass: Double = 0.0
  private val bandPeaks = doubleArrayOf(0.15, 0.15, 0.15)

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
    stopVisualizerAsync()
    super.onDestroy()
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
      viz.captureSize = min(max(2048, range[0]), range[1]) // finer bass bins
      val rate = min(30000, Visualizer.getMaxCaptureRate()) // ~30fps, mHz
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
      bassAverage = 0.0
      prevBass = 0.0
      bandPeaks.fill(0.15)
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
   * Bands: bass 20-160, mid 160-2000, high 2000-12000 Hz;
   * level = sqrt(mean magnitude / 128), clamped 0..1.
   */
  private fun emitBands(fft: ByteArray, samplingRateMilliHz: Int) {
    try {
      val now = SystemClock.uptimeMillis()
      if (now - lastEmitMs < 33) return // hard cap ~30fps
      lastEmitMs = now

      val bins = fft.size / 2
      if (bins < 8 || samplingRateMilliHz <= 0) return
      val nyquist = samplingRateMilliHz / 2000.0 // mHz -> Hz, halved

      var bassSum = 0.0
      var bassCount = 0
      var midSum = 0.0
      var midCount = 0
      var highSum = 0.0
      var highCount = 0

      for (i in 1 until bins) {
        val freq = i * nyquist / bins
        if (freq > 12000.0) break
        val magnitude = hypot(fft[2 * i].toDouble(), fft[2 * i + 1].toDouble())
        when {
          freq < 160.0 -> {
            bassSum += magnitude
            bassCount++
          }
          freq < 2000.0 -> {
            midSum += magnitude
            midCount++
          }
          else -> {
            highSum += magnitude
            highCount++
          }
        }
      }

      // Raw level: mean magnitude is tiny for bass (few bins),
      // so previous scaling sat low/flat and kick rarely fired.
      fun raw(sum: Double, count: Int): Double =
        if (count == 0) 0.0 else sqrt(sum / count / 128.0)
      // Adaptive per-band normalization: rolling peak (slow decay)
      // maps each band's recent loudest to ~1, quiet passages stay
      // low via the 0.15 floor. This is what makes the light
      // actually follow the beat at any volume/genre.
      fun norm(value: Double, band: Int): Double {
        bandPeaks[band] = max(value, bandPeaks[band] * 0.995)
        return min(1.0, value / max(bandPeaks[band], 0.15))
      }
      val bass = norm(raw(bassSum, bassCount), 0)
      val mid = norm(raw(midSum, midCount), 1)
      val high = norm(raw(highSum, highCount), 2)
      // Kick = bass onset: fast rise above rolling average.
      bassAverage += (bass - bassAverage) * 0.04
      val onset = max(0.0, bass - prevBass)
      prevBass = bass
      val kick = min(1.0, max(onset * 2.5, (bass - bassAverage * 1.15) * 2.0))

      val payload = mapOf(
        "bass" to bass,
        "mid" to mid,
        "high" to high,
        "kick" to kick,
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
