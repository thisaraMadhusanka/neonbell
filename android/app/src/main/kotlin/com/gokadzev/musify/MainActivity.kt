package com.gokadzev.musify

import android.Manifest
import android.content.pm.PackageManager
import android.media.audiofx.Visualizer
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.view.WindowCompat
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * NEONBELL beat sensor: Android Visualizer FFT -> bass/mid/high
 * band levels + kick estimate, streamed to Dart at ~30fps.
 *
 * Extends AudioServiceActivity (the documented audio_service
 * pattern; it only overrides provideFlutterEngine) so the
 * platform channels can be registered on the shared engine.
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
  private var eventSink: EventChannel.EventSink? = null
  private var visualizer: Visualizer? = null
  private var permissionResult: MethodChannel.Result? = null
  private var lastEmitMs: Long = 0
  private var bassAverage: Double = 0.0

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
      when (call.method) {
        "hasPermission" -> result.success(hasRecordPermission())
        "requestPermission" -> {
          if (hasRecordPermission()) {
            result.success(true)
          } else {
            permissionResult?.success(false)
            permissionResult = result
            ActivityCompat.requestPermissions(
              this,
              arrayOf(Manifest.permission.RECORD_AUDIO),
              PERMISSION_REQUEST_CODE,
            )
          }
        }
        "start" -> {
          val sessionId = call.argument<Int>("sessionId") ?: 0
          result.success(startVisualizer(sessionId))
        }
        "stop" -> {
          stopVisualizer()
          result.success(null)
        }
        else -> result.notImplemented()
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
    super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    if (requestCode == PERMISSION_REQUEST_CODE) {
      val granted = grantResults.isNotEmpty() &&
        grantResults[0] == PackageManager.PERMISSION_GRANTED
      permissionResult?.success(granted)
      permissionResult = null
    }
  }

  override fun onDestroy() {
    stopVisualizer()
    super.onDestroy()
  }

  private fun hasRecordPermission(): Boolean =
    ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) ==
      PackageManager.PERMISSION_GRANTED

  private fun startVisualizer(sessionId: Int): Boolean {
    stopVisualizer()
    if (!hasRecordPermission()) return false
    return try {
      // sessionId 0 = global output mix, the fallback when
      // just_audio has not published a session id yet. On some
      // devices it returns silence; Dart detects that with a
      // zero-signal watchdog and falls back to the simulated beat.
      val viz = Visualizer(sessionId)
      val range = Visualizer.getCaptureSizeRange()
      viz.captureSize = min(max(1024, range[0]), range[1])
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
      visualizer = viz
      bassAverage = 0.0
      true
    } catch (e: Exception) {
      // Permission missing, invalid session, or OEM visualizer
      // failure: report unavailable, Dart simulates instead.
      visualizer = null
      false
    }
  }

  private fun stopVisualizer() {
    try {
      visualizer?.enabled = false
      visualizer?.release()
    } catch (e: Exception) {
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

    fun level(sum: Double, count: Int): Double =
      if (count == 0) 0.0 else min(1.0, sqrt(sum / count / 128.0))

    val bass = level(bassSum, bassCount)
    val mid = level(midSum, midCount)
    val high = level(highSum, highCount)

    // Kick: bass energy spiking above its own rolling average.
    bassAverage += (bass - bassAverage) * 0.05
    val kick = min(1.0, max(0.0, (bass - bassAverage * 1.30) * 3.0))

    val payload = mapOf(
      "bass" to bass,
      "mid" to mid,
      "high" to high,
      "kick" to kick,
    )
    // EventSink must be called on the main thread.
    mainHandler.post { eventSink?.success(payload) }
  }

  companion object {
    private const val PERMISSION_REQUEST_CODE = 4711
  }
}
