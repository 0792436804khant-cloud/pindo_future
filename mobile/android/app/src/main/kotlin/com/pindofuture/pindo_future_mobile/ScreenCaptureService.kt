package com.pindofuture.pindo_future_mobile

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.annotation.RequiresApi

/**
 * Android 10+ only lets an app capture the screen (MediaProjection) while a foreground service of
 * type "mediaProjection" is running. flutter_webrtc does not start one, so without this service
 * every screen-share attempt fails with a SecurityException.
 *
 * Started from Dart (after the user accepted the system capture dialog) and stopped when sharing ends.
 */
class ScreenCaptureService : Service() {

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopSelfCompat()
            return START_NOT_STICKY
        }

        val notification = buildNotification()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startWithTypes(notification)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            isRunning = true
        } catch (e: Exception) {
            // Typically: started before the user granted capture consent (Android 14+).
            isRunning = false
            stopSelf()
        }
        return START_NOT_STICKY
    }

    /**
     * Also keeps the microphone open while another app is on screen (Android 11+). Sharing must still
     * work for a teacher who refused the microphone, so that type is dropped when not allowed.
     */
    @RequiresApi(Build.VERSION_CODES.Q)
    private fun startWithTypes(notification: Notification) {
        val projection = ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
        val micAllowed = checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && micAllowed) {
            try {
                startForeground(NOTIFICATION_ID, notification, projection or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
                return
            } catch (e: SecurityException) {
                // Microphone not available to services right now: share the screen without it.
            }
        }
        startForeground(NOTIFICATION_ID, notification, projection)
    }

    override fun onDestroy() {
        isRunning = false
        super.onDestroy()
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // The app was swiped away: stop advertising an active share.
        stopSelfCompat()
        super.onTaskRemoved(rootIntent)
    }

    private fun stopSelfCompat() {
        isRunning = false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }

    private fun buildNotification(): Notification {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "مشاركة الشاشة",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "يظهر أثناء مشاركة شاشتك مع التلاميذ في الحصة المباشرة"
                setShowBadge(false)
            }
            manager.createNotificationChannel(channel)
        }

        val openApp = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
        }
        val pendingFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        val contentIntent = openApp?.let { PendingIntent.getActivity(this, 0, it, pendingFlags) }

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder
            .setSmallIcon(R.drawable.ic_stat_pindo)
            .setContentTitle("أنت تشارك شاشتك الآن")
            .setContentText("التلاميذ يشاهدون شاشتك في الحصة المباشرة. ارجع إلى التطبيق لإيقاف المشاركة.")
            .setOngoing(true)
            .setCategory(Notification.CATEGORY_SERVICE)
            .apply { if (contentIntent != null) setContentIntent(contentIntent) }
            .build()
    }

    companion object {
        private const val CHANNEL_ID = "pindo_screen_share"
        private const val NOTIFICATION_ID = 7341
        private const val ACTION_STOP = "com.pindofuture.screen_capture.STOP"

        @Volatile
        var isRunning: Boolean = false
            private set

        fun start(context: Context) {
            val intent = Intent(context, ScreenCaptureService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun stop(context: Context) {
            if (!isRunning) {
                context.stopService(Intent(context, ScreenCaptureService::class.java))
                return
            }
            val intent = Intent(context, ScreenCaptureService::class.java).setAction(ACTION_STOP)
            try {
                context.startService(intent)
            } catch (_: Exception) {
                context.stopService(Intent(context, ScreenCaptureService::class.java))
            }
        }
    }
}
