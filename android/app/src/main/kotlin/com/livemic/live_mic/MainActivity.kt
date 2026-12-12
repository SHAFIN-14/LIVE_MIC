package com.livemic.live_mic

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioManager
import android.os.Bundle
import android.provider.Settings
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity(), LiveMicAudioEngine.Listener {

    companion object {
        private const val METHOD_CHANNEL = "com.livemic.live_mic/audio"
        private const val EVENT_CHANNEL = "com.livemic.live_mic/events"
    }

    private lateinit var engine: LiveMicAudioEngine
    private var eventSink: EventChannel.EventSink? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Ensure physical volume buttons always adjust speaker/Bluetooth media volume
        volumeControlStream = AudioManager.STREAM_MUSIC
        engine = LiveMicAudioEngine.getInstance(applicationContext)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        engine = LiveMicAudioEngine.getInstance(applicationContext)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                handleMethodCall(call, result)
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    engine.addListener(this@MainActivity)
                    events?.success(engine.getStateSnapshot())
                }

                override fun onCancel(arguments: Any?) {
                    engine.removeListener(this@MainActivity)
                    eventSink = null
                }
            })
    }

    override fun onDestroy() {
        engine.removeListener(this)
        eventSink = null
        super.onDestroy()
    }

    private fun handleMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getState" -> {
                result.success(engine.getStateSnapshot())
            }

            "startMic" -> {
                val hasMicPerm = ContextCompat.checkSelfPermission(
                    this,
                    Manifest.permission.RECORD_AUDIO
                ) == PackageManager.PERMISSION_GRANTED
                if (!hasMicPerm) {
                    result.error("PERMISSION_DENIED", "Microphone permission is required", null)
                    return
                }

                val gain = (call.argument<Number>("gain"))?.toFloat()
                val ns = call.argument<Boolean>("noiseSuppression")
                val af = call.argument<Boolean>("antiFeedback")
                val latency = call.argument<Number>("latencyMode")?.toInt()
                val pauseOnDisconnect = call.argument<Boolean>("pauseOnDisconnect")
                val prefInput = call.argument<Number>("preferredInputId")?.toInt()
                val prefOutput = call.argument<Number>("preferredOutputId")?.toInt()

                val started = engine.start(
                    gain = gain,
                    noiseSuppression = ns,
                    antiFeedback = af,
                    latencyMode = latency,
                    pauseOnDisconnect = pauseOnDisconnect,
                    preferredInputId = prefInput,
                    preferredOutputId = prefOutput
                )

                if (started) {
                    val serviceIntent = Intent(this, LiveMicForegroundService::class.java).apply {
                        action = LiveMicForegroundService.ACTION_START
                    }
                    ContextCompat.startForegroundService(this, serviceIntent)
                }
                result.success(started)
            }

            "stopMic" -> {
                engine.stop()
                val stopIntent = Intent(this, LiveMicForegroundService::class.java).apply {
                    action = LiveMicForegroundService.ACTION_STOP
                }
                startService(stopIntent)
                result.success(true)
            }

            "setMuted" -> {
                val muted = call.argument<Boolean>("muted") ?: false
                engine.setMuted(muted)
                result.success(true)
            }

            "setGain" -> {
                val gain = (call.argument<Number>("gain"))?.toFloat() ?: 1.0f
                engine.setGain(gain)
                result.success(true)
            }

            "setNoiseSuppression" -> {
                val enabled = call.argument<Boolean>("enabled") ?: true
                engine.setNoiseSuppression(enabled)
                result.success(true)
            }

            "setAntiFeedback" -> {
                val enabled = call.argument<Boolean>("enabled") ?: true
                engine.setAntiFeedback(enabled)
                result.success(true)
            }

            "setLatencyMode" -> {
                val mode = (call.argument<Number>("mode"))?.toInt() ?: LiveMicAudioEngine.LATENCY_BALANCED
                engine.setLatencyMode(mode)
                result.success(true)
            }

            "setPauseOnDisconnect" -> {
                val enabled = call.argument<Boolean>("enabled") ?: true
                engine.setPauseOnOutputDisconnect(enabled)
                result.success(true)
            }

            "setPreferredOutput" -> {
                val id = (call.argument<Number>("deviceId"))?.toInt() ?: -1
                engine.setPreferredOutput(id)
                result.success(true)
            }

            "setPreferredInput" -> {
                val id = (call.argument<Number>("deviceId"))?.toInt() ?: -1
                engine.setPreferredInput(id)
                result.success(true)
            }

            "setSystemVolume" -> {
                val volume = (call.argument<Number>("volume"))?.toDouble() ?: 0.5
                engine.setSystemVolume(volume)
                result.success(true)
            }

            "refreshDevices" -> {
                engine.notifyStateChanged(null)
                result.success(engine.getStateSnapshot())
            }

            "openBluetoothSettings" -> {
                try {
                    val intent = Intent(Settings.ACTION_BLUETOOTH_SETTINGS)
                    startActivity(intent)
                    result.success(true)
                } catch (e: Exception) {
                    result.success(false)
                }
            }

            else -> result.notImplemented()
        }
    }

    override fun onStateChanged(state: Map<String, Any?>) {
        eventSink?.success(state)
    }

    override fun onMeterUpdate(meter: Map<String, Any>) {
        eventSink?.success(meter)
    }

    override fun onServiceSyncRequired(isRunning: Boolean, isMuted: Boolean, outputLabel: String) {
        // Handled by LiveMicForegroundService
    }
}
