package com.livemic.live_mic

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat

/**
 * Foreground service keeping Live Mic streaming uninterrupted when the screen locks
 * or the user switches apps, with lockscreen/notification Mute and Stop controls.
 */
class LiveMicForegroundService : Service(), LiveMicAudioEngine.Listener {

    companion object {
        const val ACTION_START = "com.livemic.live_mic.action.START"
        const val ACTION_STOP = "com.livemic.live_mic.action.STOP"
        const val ACTION_TOGGLE_MUTE = "com.livemic.live_mic.action.TOGGLE_MUTE"

        private const val CHANNEL_ID = "live_mic_service_channel"
        private const val NOTIFICATION_ID = 1001
    }

    private lateinit var engine: LiveMicAudioEngine
    private var wakeLock: PowerManager.WakeLock? = null
    private var isForegroundStarted = false

    override fun onCreate() {
        super.onCreate()
        engine = LiveMicAudioEngine.getInstance(applicationContext)
        createNotificationChannel()
        engine.addListener(this)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                engine.stop()
                stopServiceCleanly()
                return START_NOT_STICKY
            }

            ACTION_TOGGLE_MUTE -> {
                if (engine.isRunning) {
                    engine.toggleMute()
                    ensureForegroundNotification()
                } else {
                    stopServiceCleanly()
                }
                return START_NOT_STICKY
            }

            else -> {
                // Must call startForeground immediately when started via startForegroundService
                ensureForegroundNotification()
                acquireWakeLock()
                if (!engine.isRunning) {
                    val started = engine.start()
                    if (!started) {
                        stopServiceCleanly()
                        return START_NOT_STICKY
                    }
                }
                ensureForegroundNotification()
                return START_NOT_STICKY
            }
        }
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // Stop active mic capture if user explicitly swipes the app away from Recents
        engine.stop()
        stopServiceCleanly()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        engine.removeListener(this)
        releaseWakeLock()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStateChanged(state: Map<String, Any?>) {}

    override fun onMeterUpdate(meter: Map<String, Any>) {}

    override fun onServiceSyncRequired(isRunning: Boolean, isMuted: Boolean, outputLabel: String) {
        if (!isRunning) {
            stopServiceCleanly()
        } else if (isForegroundStarted) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(NOTIFICATION_ID, buildNotification(isMuted, outputLabel))
        }
    }

    private fun ensureForegroundNotification() {
        val snapshot = engine.getStateSnapshot()
        val outName = (snapshot["activeOutputDevice"] as? Map<*, *>)?.get("name")?.toString()
            ?: "Phone Speaker"
        val notification = buildNotification(engine.isMuted, outName)

        if (!isForegroundStarted) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE or
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
                )
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            isForegroundStarted = true
        } else {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(NOTIFICATION_ID, notification)
        }
    }

    private fun buildNotification(isMuted: Boolean, outputLabel: String): Notification {
        val openAppIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentPendingIntent = PendingIntent.getActivity(
            this,
            0,
            openAppIntent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )

        val muteIntent = Intent(this, LiveMicForegroundService::class.java).apply {
            action = ACTION_TOGGLE_MUTE
        }
        val mutePendingIntent = PendingIntent.getService(
            this,
            1,
            muteIntent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )

        val stopIntent = Intent(this, LiveMicForegroundService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPendingIntent = PendingIntent.getService(
            this,
            2,
            stopIntent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )

        val title = if (isMuted) "Live Mic Muted" else "Live Mic Active"
        val text = if (isMuted) {
            "Mic muted • Connected to $outputLabel"
        } else {
            "Streaming to $outputLabel"
        }
        val muteLabel = if (isMuted) "Unmute" else "Mute"

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_mic_notification)
            .setContentTitle(title)
            .setContentText(text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setContentIntent(contentPendingIntent)
            .addAction(R.drawable.ic_mute_notification, muteLabel, mutePendingIntent)
            .addAction(R.drawable.ic_stop_notification, "Stop Mic", stopPendingIntent)
            .build()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Live Mic Active Session",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Shows controls while Live Mic is streaming audio in the background"
                setShowBadge(false)
                setSound(null, null)
                enableVibration(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.createNotificationChannel(channel)
        }
    }

    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) return
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "LiveMic::AudioStreamLock").apply {
            setReferenceCounted(false)
            acquire(12 * 60 * 60 * 1000L) // 12-hour safety timeout
        }
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
        } catch (_: Throwable) {
        }
        wakeLock = null
    }

    private fun stopServiceCleanly() {
        isForegroundStarted = false
        releaseWakeLock()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }
}
