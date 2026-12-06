package com.huaband.app

import android.app.Notification
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Log
import androidx.annotation.RequiresApi

/**
 * Forwards Android notifications to the band.
 *
 * The service and the Flutter engine live in different processes/components, so
 * delivery goes through a static hook that [MainActivity] installs.
 */
class BandNotificationListener : NotificationListenerService() {

    companion object {
        private const val TAG = "HuaBandNotif"

        /** appName, title, body, notification key, packageName */
        @Volatile
        var onNotification: ((String, String, String, String, String) -> Unit)? = null

        @Volatile
        var onRemoved: ((String) -> Unit)? = null

        fun isEnabled(context: Context): Boolean {
            val flat = android.provider.Settings.Secure.getString(
                context.contentResolver,
                "enabled_notification_listeners"
            ) ?: return false
            val cn = ComponentName(context, BandNotificationListener::class.java)
            return flat.split(":").any {
                ComponentName.unflattenFromString(it) == cn
            }
        }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        try {
            val n = sbn.notification ?: return
            val extras = n.extras ?: return

            // Skip our own foreground-service notification and group summaries.
            if (sbn.packageName == packageName) return
            if ((n.flags and Notification.FLAG_GROUP_SUMMARY) != 0) return

            val appName = packageManager.getApplicationLabel(
                packageManager.getApplicationInfo(sbn.packageName, 0)
            ).toString()
            val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: ""
            val body = (extras.getCharSequence(Notification.EXTRA_TEXT)
                ?: extras.getCharSequence(Notification.EXTRA_BIG_TEXT))?.toString() ?: ""
            if (title.isBlank() && body.isBlank()) return

            onNotification?.invoke(appName, title, body, sbn.key, sbn.packageName)
        } catch (e: Exception) {
            Log.w(TAG, "onNotificationPosted failed: ${e.message}")
        }
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification) {
        onRemoved?.invoke(sbn.key)
    }
}

/** Polls the active media session so the band can show what is playing. */
class MediaBridge(private val context: Context) {

    companion object {
        private const val TAG = "HuaBandMedia"
    }

    private val handler = Handler(Looper.getMainLooper())
    private var running = false
    private var lastSignature = ""

    /** artist, title, isPlaying, positionMs */
    @Volatile
    var onTrack: ((String, String, Boolean, Long) -> Unit)? = null

    private val sessionManager: MediaSessionManager? by lazy {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            context.getSystemService(Context.MEDIA_SESSION_SERVICE) as? MediaSessionManager
        } else null
    }

    private val listener = object : MediaSessionManager.OnActiveSessionsChangedListener {
        override fun onActiveSessionsChanged(controllers: MutableList<MediaController>?) {
            pollOnce()
        }
    }

    fun start() {
        if (running) return
        running = true
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                sessionManager?.addOnActiveSessionsChangedListener(listener, null)
            }
        } catch (e: SecurityException) {
            Log.w(TAG, "no notification access for media sessions: ${e.message}")
        }
        handler.post(object : Runnable {
            override fun run() {
                pollOnce()
                if (running) handler.postDelayed(this, 2000)
            }
        })
    }

    fun stop() {
        running = false
        handler.removeCallbacksAndMessages(null)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                sessionManager?.removeOnActiveSessionsChangedListener(listener)
            }
        } catch (_: Exception) {
        }
    }

    private fun pollOnce() {
        try {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.LOLLIPOP) return
            val controllers = sessionManager?.getActiveSessions(null) ?: return
            val c = controllers.firstOrNull {
                it.playbackState?.state == PlaybackState.STATE_PLAYING
            } ?: controllers.firstOrNull() ?: return

            val meta = c.metadata ?: return
            val artist = meta.getString(MediaMetadata.METADATA_KEY_ARTIST)
                ?: meta.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST) ?: ""
            val title = meta.getString(MediaMetadata.METADATA_KEY_TITLE) ?: return
            val playing = c.playbackState?.state == PlaybackState.STATE_PLAYING
            val pos = c.playbackState?.position ?: 0L

            val sig = "$artist|$title|$playing"
            if (sig != lastSignature) {
                lastSignature = sig
                onTrack?.invoke(artist, title, playing, pos)
            }
        } catch (e: Exception) {
            Log.w(TAG, "pollOnce failed: ${e.message}")
        }
    }
}
