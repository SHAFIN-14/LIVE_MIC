package com.livemic.live_mic

import android.annotation.SuppressLint
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioAttributes
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioRouting
import android.media.AudioTrack
import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler
import android.media.audiofx.NoiseSuppressor
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import androidx.core.content.ContextCompat
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Low-latency real-time microphone-to-speaker engine for Android.
 *
 * Uses native AudioRecord + AudioTrack (PERFORMANCE_MODE_LOW_LATENCY) on a dedicated
 * THREAD_PRIORITY_URGENT_AUDIO thread with zero heap allocations inside the audio loop.
 */
class LiveMicAudioEngine private constructor(context: Context) {

    companion object {
        @Volatile
        private var instance: LiveMicAudioEngine? = null

        fun getInstance(context: Context): LiveMicAudioEngine {
            return instance ?: synchronized(this) {
                instance ?: LiveMicAudioEngine(context.applicationContext).also { instance = it }
            }
        }

        const val LATENCY_ULTRA_LOW = 0
        const val LATENCY_BALANCED = 1
        const val LATENCY_STABLE = 2
    }

    interface Listener {
        fun onStateChanged(state: Map<String, Any?>)
        fun onMeterUpdate(meter: Map<String, Any>)
        fun onServiceSyncRequired(isRunning: Boolean, isMuted: Boolean, outputLabel: String)
    }

    private val appContext = context.applicationContext
    private val audioManager = appContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val mainHandler = Handler(Looper.getMainLooper())
    private val dsp = AudioDspProcessor()
    private val engineLock = Any()

    private val listeners = LinkedHashSet<Listener>()

    @Volatile var isRunning: Boolean = false
        private set
    @Volatile var isMuted: Boolean = false
        private set
    @Volatile var gain: Float = 1.0f
        private set
    @Volatile var noiseSuppressionEnabled: Boolean = true
        private set
    @Volatile var antiFeedbackEnabled: Boolean = true
        private set
    @Volatile var latencyMode: Int = LATENCY_BALANCED
        private set
    @Volatile var pauseOnOutputDisconnect: Boolean = true
        private set
    @Volatile var preferredOutputId: Int = -1
        private set
    @Volatile var preferredInputId: Int = -1
        private set

    @Volatile private var activeSampleRate: Int = 48000
    @Volatile private var estimatedLatencyMs: Double = 18.0
    @Volatile private var hwNoiseSuppressorAvailable: Boolean = false
    @Volatile private var hwAecAvailable: Boolean = false
    @Volatile private var lastExternalOutputConnected: Boolean = false

    private var audioThread: Thread? = null
    private var audioRecord: AudioRecord? = null
    private var audioTrack: AudioTrack? = null
    private var noiseSuppressor: NoiseSuppressor? = null
    private var echoCanceler: AcousticEchoCanceler? = null
    private var focusRequest: AudioFocusRequest? = null
    private var routingListener: AudioRouting.OnRoutingChangedListener? = null
    private var telemetryScheduled = false

    private val focusChangeListener = AudioManager.OnAudioFocusChangeListener { focusChange ->
        when (focusChange) {
            AudioManager.AUDIOFOCUS_LOSS -> {
                stop(reason = "Audio interrupted by another app or phone call")
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                if (isRunning && !isMuted) {
                    setMuted(true, statusMessage = "Temporarily muted for incoming call or alert")
                }
            }
            // Ignore AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK so brief alerts don't disrupt live mic
        }
    }

    private val deviceCallback = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>) {
            handleDeviceTopologyChanged()
        }

        override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>) {
            handleDeviceTopologyChanged()
        }
    }

    private val volumeReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == "android.media.VOLUME_CHANGED_ACTION") {
                notifyStateChanged(null)
            }
        }
    }

    private val telemetryRunnable = object : Runnable {
        override fun run() {
            if (!isRunning) {
                telemetryScheduled = false
                return
            }
            val meter = HashMap<String, Any>(7)
            meter["type"] = "meter"
            meter["rms"] = dsp.lastInputRms.toDouble()
            meter["peak"] = dsp.lastInputPeak.toDouble()
            meter["output"] = dsp.lastOutputLevel.toDouble()
            meter["dbfs"] = dsp.lastDbfs.toDouble()
            meter["limiter"] = dsp.lastLimiterActive
            meter["feedback"] = dsp.lastFeedbackDetected

            synchronized(listeners) {
                for (l in listeners) {
                    l.onMeterUpdate(meter)
                }
            }
            mainHandler.postDelayed(this, 33L)
        }
    }

    init {
        queryOptimalHardwareProperties()
        lastExternalOutputConnected = hasExternalOutputDevice()
        audioManager.registerAudioDeviceCallback(deviceCallback, mainHandler)
        val filter = IntentFilter("android.media.VOLUME_CHANGED_ACTION")
        ContextCompat.registerReceiver(appContext, volumeReceiver, filter, ContextCompat.RECEIVER_EXPORTED)
    }

    fun addListener(listener: Listener) {
        synchronized(listeners) {
            listeners.add(listener)
        }
    }

    fun removeListener(listener: Listener) {
        synchronized(listeners) {
            listeners.remove(listener)
        }
    }

    private fun queryOptimalHardwareProperties() {
        val sr = audioManager.getProperty(AudioManager.PROPERTY_OUTPUT_SAMPLE_RATE)?.toIntOrNull()
        activeSampleRate = when {
            sr != null && sr in 16000..48000 -> sr
            else -> 48000
        }
    }

    @SuppressLint("MissingPermission")
    fun start(
        gain: Float? = null,
        noiseSuppression: Boolean? = null,
        antiFeedback: Boolean? = null,
        latencyMode: Int? = null,
        pauseOnDisconnect: Boolean? = null,
        preferredInputId: Int? = null,
        preferredOutputId: Int? = null
    ): Boolean {
        synchronized(engineLock) {
            gain?.let { this.gain = it.coerceIn(0f, 3.0f) }
            noiseSuppression?.let { this.noiseSuppressionEnabled = it }
            antiFeedback?.let { this.antiFeedbackEnabled = it }
            latencyMode?.let { this.latencyMode = it.coerceIn(0, 2) }
            pauseOnDisconnect?.let { this.pauseOnOutputDisconnect = it }
            preferredInputId?.let { this.preferredInputId = it }
            preferredOutputId?.let { this.preferredOutputId = it }

            syncDspParameters()

            if (isRunning) {
                applyRoutingPreferencesLocked()
                notifyStateChanged(null)
                return true
            }

            queryOptimalHardwareProperties()
            val sampleRate = activeSampleRate
            val burstFrames = (audioManager.getProperty(AudioManager.PROPERTY_OUTPUT_FRAMES_PER_BUFFER)
                ?.toIntOrNull() ?: 256).coerceIn(128, 1024)

            val chunkFrames = when (this.latencyMode) {
                LATENCY_ULTRA_LOW -> max(burstFrames, 192)
                LATENCY_STABLE -> max(burstFrames * 3, 512)
                else -> max(burstFrames * 2, 384)
            }

            val minRecordBytes = AudioRecord.getMinBufferSize(
                sampleRate,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT
            )
            val minTrackBytes = AudioTrack.getMinBufferSize(
                sampleRate,
                AudioFormat.CHANNEL_OUT_MONO,
                AudioFormat.ENCODING_PCM_16BIT
            )

            if (minRecordBytes <= 0 || minTrackBytes <= 0) {
                notifyStateChanged("Unsupported audio hardware configuration")
                return false
            }

            val bytesPerFrame = 2 // 16-bit mono
            val recordBufferBytes = max(minRecordBytes, chunkFrames * 4 * bytesPerFrame)
            val trackMultiplier = when (this.latencyMode) {
                LATENCY_ULTRA_LOW -> 2
                LATENCY_STABLE -> 4
                else -> 3
            }
            val trackBufferBytes = max(minTrackBytes, chunkFrames * trackMultiplier * bytesPerFrame)

            // Keep MODE_NORMAL so Bluetooth speakers use high-quality A2DP instead of degraded SCO
            audioManager.mode = AudioManager.MODE_NORMAL
            requestAudioFocusLocked()

            val record: AudioRecord
            val track: AudioTrack
            try {
                record = AudioRecord(
                    MediaRecorder.AudioSource.MIC,
                    sampleRate,
                    AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT,
                    recordBufferBytes
                )
                if (record.state != AudioRecord.STATE_INITIALIZED) {
                    record.release()
                    abandonAudioFocusLocked()
                    notifyStateChanged("Could not initialize microphone")
                    return false
                }

                val attributes = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build()

                val format = AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setSampleRate(sampleRate)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .build()

                val trackBuilder = AudioTrack.Builder()
                    .setAudioAttributes(attributes)
                    .setAudioFormat(format)
                    .setBufferSizeInBytes(trackBufferBytes)
                    .setTransferMode(AudioTrack.MODE_STREAM)

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    trackBuilder.setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY)
                }

                track = trackBuilder.build()
                if (track.state != AudioTrack.STATE_INITIALIZED) {
                    track.release()
                    record.release()
                    abandonAudioFocusLocked()
                    notifyStateChanged("Could not initialize audio output")
                    return false
                }
            } catch (e: SecurityException) {
                abandonAudioFocusLocked()
                notifyStateChanged("Microphone permission required")
                return false
            } catch (e: Exception) {
                abandonAudioFocusLocked()
                notifyStateChanged("Audio error: ${e.message ?: "failed to start"}")
                return false
            }

            audioRecord = record
            audioTrack = track
            attachHardwareEffectsLocked(record.audioSessionId)
            applyRoutingPreferencesLocked()

            val listener = AudioRouting.OnRoutingChangedListener {
                mainHandler.post { notifyStateChanged(null) }
            }
            routingListener = listener
            track.addOnRoutingChangedListener(listener, mainHandler)

            dsp.reset(sampleRate)
            syncDspParameters()

            val trackFrames = trackBufferBytes / bytesPerFrame
            estimatedLatencyMs = ((trackFrames + chunkFrames) * 1000.0 / sampleRate)
            lastExternalOutputConnected = hasExternalOutputDevice()

            isMuted = false
            dsp.muted = false
            isRunning = true

            val worker = Thread({
                runAudioLoop(record, track, chunkFrames)
            }, "LiveMicAudioThread")
            audioThread = worker
            worker.start()

            scheduleTelemetry()
            notifyStateChanged(null)
            return true
        }
    }

    fun stop(reason: String? = null) {
        val threadToJoin: Thread?
        synchronized(engineLock) {
            if (!isRunning && audioRecord == null && audioTrack == null) {
                notifyStateChanged(reason)
                return
            }
            isRunning = false
            threadToJoin = audioThread
            audioThread = null
        }

        try {
            threadToJoin?.join(450)
        } catch (_: InterruptedException) {
        }

        synchronized(engineLock) {
            cleanupAudioResourcesLocked()
            abandonAudioFocusLocked()
            isMuted = false
            dsp.muted = false
            notifyStateChanged(reason)
        }
    }

    private fun runAudioLoop(record: AudioRecord, track: AudioTrack, chunkFrames: Int) {
        Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_AUDIO)
        val buffer = ShortArray(chunkFrames)
        var errorReason: String? = null

        try {
            track.play()
            record.startRecording()

            while (isRunning) {
                val readCount = record.read(buffer, 0, chunkFrames)
                if (readCount > 0) {
                    dsp.processBlock(buffer, readCount)
                    val written = track.write(buffer, 0, readCount, AudioTrack.WRITE_BLOCKING)
                    if (written < 0) {
                        errorReason = "Audio output interrupted"
                        break
                    }
                } else if (readCount < 0) {
                    errorReason = "Microphone capture interrupted"
                    break
                }
            }
        } catch (e: Exception) {
            if (isRunning) {
                errorReason = "Audio stream error: ${e.message ?: "stopped"}"
            }
        } finally {
            if (isRunning) {
                mainHandler.post { stop(errorReason) }
            }
        }
    }

    private fun attachHardwareEffectsLocked(sessionId: Int) {
        try {
            hwNoiseSuppressorAvailable = NoiseSuppressor.isAvailable()
            if (hwNoiseSuppressorAvailable) {
                noiseSuppressor = NoiseSuppressor.create(sessionId)?.apply {
                    enabled = noiseSuppressionEnabled
                }
            }
        } catch (_: Throwable) {
            hwNoiseSuppressorAvailable = false
            noiseSuppressor = null
        }

        try {
            hwAecAvailable = AcousticEchoCanceler.isAvailable()
            if (hwAecAvailable) {
                echoCanceler = AcousticEchoCanceler.create(sessionId)?.apply {
                    enabled = antiFeedbackEnabled
                }
            }
        } catch (_: Throwable) {
            hwAecAvailable = false
            echoCanceler = null
        }
    }

    private fun cleanupAudioResourcesLocked() {
        mainHandler.removeCallbacks(telemetryRunnable)
        telemetryScheduled = false

        try {
            routingListener?.let { audioTrack?.removeOnRoutingChangedListener(it) }
        } catch (_: Throwable) {
        }
        routingListener = null

        try {
            noiseSuppressor?.release()
        } catch (_: Throwable) {
        }
        noiseSuppressor = null

        try {
            echoCanceler?.release()
        } catch (_: Throwable) {
        }
        echoCanceler = null

        try {
            audioRecord?.stop()
        } catch (_: Throwable) {
        }
        try {
            audioRecord?.release()
        } catch (_: Throwable) {
        }
        audioRecord = null

        try {
            audioTrack?.pause()
            audioTrack?.flush()
            audioTrack?.stop()
        } catch (_: Throwable) {
        }
        try {
            audioTrack?.release()
        } catch (_: Throwable) {
        }
        audioTrack = null
    }

    private fun applyRoutingPreferencesLocked() {
        val record = audioRecord
        if (record != null) {
            val inputs = audioManager.getDevices(AudioManager.GET_DEVICES_INPUTS)
            val chosenInput = if (preferredInputId != -1) {
                inputs.firstOrNull { it.id == preferredInputId }
            } else {
                // Default to phone's built-in mic so BT speaker never captures from a low-quality SCO mic
                inputs.firstOrNull { it.type == AudioDeviceInfo.TYPE_BUILTIN_MIC }
            }
            record.setPreferredDevice(chosenInput)
        }

        val track = audioTrack
        if (track != null) {
            val chosenOutput = if (preferredOutputId != -1) {
                audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
                    .firstOrNull { it.id == preferredOutputId }
            } else {
                null
            }
            track.setPreferredDevice(chosenOutput)
        }
    }

    private fun handleDeviceTopologyChanged() {
        val currentExternal = hasExternalOutputDevice()
        val outputs = getSelectableOutputDevices()
        val inputs = getSelectableInputDevices()

        if (preferredOutputId != -1 && outputs.none { it.id == preferredOutputId }) {
            preferredOutputId = -1
        }
        if (preferredInputId != -1 && inputs.none { it.id == preferredInputId }) {
            preferredInputId = -1
        }

        if (isRunning && pauseOnOutputDisconnect && lastExternalOutputConnected && !currentExternal) {
            lastExternalOutputConnected = false
            stop(reason = "External speaker disconnected — mic stopped to prevent feedback")
            return
        }

        lastExternalOutputConnected = currentExternal
        if (isRunning) {
            synchronized(engineLock) {
                applyRoutingPreferencesLocked()
            }
        }
        notifyStateChanged(null)
    }

    fun setGain(newGain: Float) {
        gain = newGain.coerceIn(0f, 3.0f)
        dsp.gain = gain
        notifyStateChanged(null)
    }

    fun setMuted(muted: Boolean, statusMessage: String? = null) {
        isMuted = muted
        dsp.muted = muted
        notifyStateChanged(statusMessage)
    }

    fun toggleMute() {
        if (!isRunning) return
        setMuted(!isMuted)
    }

    fun setNoiseSuppression(enabled: Boolean) {
        noiseSuppressionEnabled = enabled
        dsp.noiseSuppressionEnabled = enabled
        try {
            noiseSuppressor?.enabled = enabled
        } catch (_: Throwable) {
        }
        notifyStateChanged(null)
    }

    fun setAntiFeedback(enabled: Boolean) {
        antiFeedbackEnabled = enabled
        dsp.antiFeedbackEnabled = enabled
        try {
            echoCanceler?.enabled = enabled
        } catch (_: Throwable) {
        }
        notifyStateChanged(null)
    }

    fun setLatencyMode(mode: Int) {
        val clamped = mode.coerceIn(0, 2)
        if (latencyMode == clamped) return
        latencyMode = clamped
        if (isRunning) {
            stop()
            start()
        } else {
            notifyStateChanged(null)
        }
    }

    fun setPauseOnOutputDisconnect(enabled: Boolean) {
        pauseOnOutputDisconnect = enabled
        notifyStateChanged(null)
    }

    fun setPreferredOutput(deviceId: Int) {
        preferredOutputId = deviceId
        if (isRunning) {
            synchronized(engineLock) {
                applyRoutingPreferencesLocked()
            }
        }
        notifyStateChanged(null)
    }

    fun setPreferredInput(deviceId: Int) {
        preferredInputId = deviceId
        if (isRunning) {
            synchronized(engineLock) {
                applyRoutingPreferencesLocked()
            }
        }
        notifyStateChanged(null)
    }

    fun setSystemVolume(normalized: Double) {
        val maxVol = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
        val targetIdx = (normalized.coerceIn(0.0, 1.0) * maxVol).roundToInt().coerceIn(0, maxVol)
        audioManager.setStreamVolume(AudioManager.STREAM_MUSIC, targetIdx, 0)
        notifyStateChanged(null)
    }

    fun getSystemVolumeNormalized(): Double {
        val maxVol = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
        val curVol = audioManager.getStreamVolume(AudioManager.STREAM_MUSIC).coerceIn(0, maxVol)
        return curVol.toDouble() / maxVol.toDouble()
    }

    private fun syncDspParameters() {
        dsp.gain = gain
        dsp.muted = isMuted
        dsp.noiseSuppressionEnabled = noiseSuppressionEnabled
        dsp.antiFeedbackEnabled = antiFeedbackEnabled
    }

    private fun scheduleTelemetry() {
        if (!telemetryScheduled) {
            telemetryScheduled = true
            mainHandler.postDelayed(telemetryRunnable, 33L)
        }
    }

    private fun requestAudioFocusLocked() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build()
            val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(attrs)
                .setOnAudioFocusChangeListener(focusChangeListener, mainHandler)
                .build()
            focusRequest = req
            audioManager.requestAudioFocus(req)
        } else {
            @Suppress("DEPRECATION")
            audioManager.requestAudioFocus(
                focusChangeListener,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN
            )
        }
    }

    private fun abandonAudioFocusLocked() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
            focusRequest = null
        } else {
            @Suppress("DEPRECATION")
            audioManager.abandonAudioFocus(focusChangeListener)
        }
    }

    private fun getSelectableOutputDevices(): List<AudioDeviceInfo> {
        return audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS).filter { dev ->
            isRelevantOutputType(dev.type)
        }
    }

    private fun getSelectableInputDevices(): List<AudioDeviceInfo> {
        return audioManager.getDevices(AudioManager.GET_DEVICES_INPUTS).filter { dev ->
            dev.type == AudioDeviceInfo.TYPE_BUILTIN_MIC ||
                dev.type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                dev.type == AudioDeviceInfo.TYPE_USB_HEADSET ||
                dev.type == AudioDeviceInfo.TYPE_USB_DEVICE
        }
    }

    private fun isRelevantOutputType(type: Int): Boolean {
        if (type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
            type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
            type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
            type == AudioDeviceInfo.TYPE_USB_HEADSET ||
            type == AudioDeviceInfo.TYPE_USB_DEVICE ||
            type == AudioDeviceInfo.TYPE_AUX_LINE ||
            type == AudioDeviceInfo.TYPE_LINE_ANALOG ||
            type == AudioDeviceInfo.TYPE_LINE_DIGITAL ||
            type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
        ) {
            return true
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P && type == AudioDeviceInfo.TYPE_HEARING_AID) {
            return true
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && type == AudioDeviceInfo.TYPE_BLE_HEADSET) {
            return true
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && type == AudioDeviceInfo.TYPE_BLE_SPEAKER) {
            return true
        }
        return false
    }

    private fun categoryForOutputType(type: Int): String {
        if (type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP) return "bluetooth"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P && type == AudioDeviceInfo.TYPE_HEARING_AID) return "bluetooth"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && type == AudioDeviceInfo.TYPE_BLE_HEADSET) return "bluetooth"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && type == AudioDeviceInfo.TYPE_BLE_SPEAKER) return "bluetooth"
        if (type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
            type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
            type == AudioDeviceInfo.TYPE_USB_HEADSET ||
            type == AudioDeviceInfo.TYPE_USB_DEVICE ||
            type == AudioDeviceInfo.TYPE_AUX_LINE ||
            type == AudioDeviceInfo.TYPE_LINE_ANALOG ||
            type == AudioDeviceInfo.TYPE_LINE_DIGITAL
        ) {
            return "wired"
        }
        return "speaker"
    }

    private fun hasExternalOutputDevice(): Boolean {
        return getSelectableOutputDevices().any { categoryForOutputType(it.type) != "speaker" }
    }

    private fun resolveActiveOutputDevice(): AudioDeviceInfo? {
        val track = audioTrack
        if (isRunning && track != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            val routed = track.routedDevice
            if (routed != null && isRelevantOutputType(routed.type)) {
                return routed
            }
        }

        val outputs = getSelectableOutputDevices()
        if (preferredOutputId != -1) {
            outputs.firstOrNull { it.id == preferredOutputId }?.let { return it }
        }

        // Default priority mirrors Android USAGE_MEDIA routing: Bluetooth / Wired before Built-in Speaker
        outputs.firstOrNull { categoryForOutputType(it.type) == "bluetooth" }?.let { return it }
        outputs.firstOrNull { categoryForOutputType(it.type) == "wired" }?.let { return it }
        return outputs.firstOrNull { it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER } ?: outputs.firstOrNull()
    }

    private fun resolveActiveInputDevice(): AudioDeviceInfo? {
        val record = audioRecord
        if (isRunning && record != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            record.routedDevice?.let { return it }
        }
        val inputs = getSelectableInputDevices()
        if (preferredInputId != -1) {
            inputs.firstOrNull { it.id == preferredInputId }?.let { return it }
        }
        return inputs.firstOrNull { it.type == AudioDeviceInfo.TYPE_BUILTIN_MIC } ?: inputs.firstOrNull()
    }

    private fun formatOutputDevice(dev: AudioDeviceInfo): Map<String, Any> {
        val category = categoryForOutputType(dev.type)
        val rawName = dev.productName?.toString()?.trim().orEmpty()
        val displayName = when {
            category == "speaker" -> "Phone Speaker"
            rawName.isNotEmpty() && !rawName.equals(Build.MODEL, ignoreCase = true) -> rawName
            category == "bluetooth" -> "Bluetooth Speaker"
            dev.type == AudioDeviceInfo.TYPE_USB_HEADSET || dev.type == AudioDeviceInfo.TYPE_USB_DEVICE -> "USB Audio Output"
            dev.type == AudioDeviceInfo.TYPE_WIRED_HEADSET -> "Wired Headset"
            else -> "Wired Headphones / AUX"
        }
        return mapOf(
            "id" to dev.id,
            "name" to displayName,
            "category" to category,
            "type" to dev.type
        )
    }

    private fun formatInputDevice(dev: AudioDeviceInfo): Map<String, Any> {
        val rawName = dev.productName?.toString()?.trim().orEmpty()
        val displayName = when {
            dev.type == AudioDeviceInfo.TYPE_BUILTIN_MIC -> "Phone Microphone"
            rawName.isNotEmpty() && !rawName.equals(Build.MODEL, ignoreCase = true) -> rawName
            dev.type == AudioDeviceInfo.TYPE_WIRED_HEADSET -> "Wired Headset Mic"
            else -> "External USB Mic"
        }
        return mapOf(
            "id" to dev.id,
            "name" to displayName,
            "category" to if (dev.type == AudioDeviceInfo.TYPE_BUILTIN_MIC) "phone" else "external",
            "type" to dev.type
        )
    }

    fun getStateSnapshot(statusMessage: String? = null): Map<String, Any?> {
        val activeOut = resolveActiveOutputDevice()?.let { formatOutputDevice(it) }
            ?: mapOf("id" to -1, "name" to "Phone Speaker", "category" to "speaker", "type" to AudioDeviceInfo.TYPE_BUILTIN_SPEAKER)
        val activeIn = resolveActiveInputDevice()?.let { formatInputDevice(it) }
            ?: mapOf("id" to -1, "name" to "Phone Microphone", "category" to "phone", "type" to AudioDeviceInfo.TYPE_BUILTIN_MIC)

        val outputList = getSelectableOutputDevices().map { formatOutputDevice(it) }
        val inputList = getSelectableInputDevices().map { formatInputDevice(it) }

        return mapOf(
            "type" to "state",
            "isRunning" to isRunning,
            "isMuted" to isMuted,
            "gain" to gain.toDouble(),
            "noiseSuppression" to noiseSuppressionEnabled,
            "antiFeedback" to antiFeedbackEnabled,
            "latencyMode" to latencyMode,
            "pauseOnDisconnect" to pauseOnOutputDisconnect,
            "preferredOutputId" to preferredOutputId,
            "preferredInputId" to preferredInputId,
            "systemVolume" to getSystemVolumeNormalized(),
            "sampleRate" to activeSampleRate,
            "latencyMs" to estimatedLatencyMs,
            "hwNoiseSuppressorAvailable" to NoiseSuppressor.isAvailable(),
            "hwAecAvailable" to AcousticEchoCanceler.isAvailable(),
            "activeOutputDevice" to activeOut,
            "activeInputDevice" to activeIn,
            "outputDevices" to outputList,
            "inputDevices" to inputList,
            "statusMessage" to statusMessage
        )
    }

    fun notifyStateChanged(statusMessage: String?) {
        val snapshot = getStateSnapshot(statusMessage)
        val outName = (snapshot["activeOutputDevice"] as? Map<*, *>)?.get("name")?.toString() ?: "Phone Speaker"
        val running = isRunning
        val muted = isMuted

        val dispatch = {
            synchronized(listeners) {
                for (l in listeners) {
                    l.onStateChanged(snapshot)
                    l.onServiceSyncRequired(running, muted, outName)
                }
            }
        }
        if (Looper.myLooper() == Looper.getMainLooper()) {
            dispatch()
        } else {
            mainHandler.post { dispatch() }
        }
    }
}
