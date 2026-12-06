package com.huaband.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import android.util.Log
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor

/**
 * Foreground service that keeps HuaBand syncing in the background even when the
 * UI activity is closed. Runs a headless [FlutterEngine] on `backgroundMain`
 * and shares the single RFCOMM socket through [RfcommBridge].
 */
class BandLinkService : Service() {
    companion object {
        private const val TAG = "HuaBandService"
        const val CHANNEL_ID = "huaband_link"
        const val NOTIFICATION_ID = 4201

        fun start(context: Context, text: String) {
            val i = Intent(context, BandLinkService::class.java).apply {
                putExtra("text", text)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(i)
            } else {
                context.startService(i)
            }
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, BandLinkService::class.java))
        }
    }

    private var currentText = "Background sync active"
    private var bgEngine: FlutterEngine? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        currentText = intent?.getStringExtra("text") ?: currentText
        createChannel()
        startForeground(NOTIFICATION_ID, buildNotification(currentText))
        ensureBackgroundEngine()
        return START_STICKY
    }

    private fun ensureBackgroundEngine() {
        if (bgEngine != null) return
        try {
            val loader = FlutterInjector.instance().flutterLoader()
            if (!loader.initialized()) {
                loader.startInitialization(applicationContext)
                loader.ensureInitializationComplete(applicationContext, null)
            }
            val engine = FlutterEngine(applicationContext)
            RfcommBridge.attach(applicationContext, engine, isUi = false)
            val entrypoint = DartExecutor.DartEntrypoint(
                loader.findAppBundlePath(),
                "backgroundMain"
            )
            engine.dartExecutor.executeDartEntrypoint(entrypoint)
            bgEngine = engine
            Log.i(TAG, "Headless backgroundMain engine started")
        } catch (e: Exception) {
            Log.e(TAG, "Failed to start background engine: ${e.message}")
        }
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val mgr = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (mgr.getNotificationChannel(CHANNEL_ID) != null) return
        val ch = NotificationChannel(
            CHANNEL_ID,
            "Band link",
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "Keeps background sync with Band 11 Pro active"
            setShowBadge(false)
        }
        mgr.createNotificationChannel(ch)
    }

    private fun buildNotification(text: String): Notification {
        val open = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val pi = PendingIntent.getActivity(
            this,
            0,
            open,
            PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M)
                    PendingIntent.FLAG_IMMUTABLE else 0)
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder
            .setContentTitle("HuaBand")
            .setContentText(text)
            .setSmallIcon(android.R.drawable.stat_sys_data_bluetooth)
            .setOngoing(true)
            .setContentIntent(pi)
            .build()
    }

    override fun onDestroy() {
        try {
            bgEngine?.destroy()
            bgEngine = null
        } catch (_: Throwable) {}
        try {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } catch (_: Throwable) {}
        super.onDestroy()
    }
}
