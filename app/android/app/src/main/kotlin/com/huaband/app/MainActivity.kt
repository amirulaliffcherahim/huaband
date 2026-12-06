package com.huaband.app

import android.Manifest
import android.bluetooth.BluetoothDevice
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import android.telephony.PhoneStateListener
import android.telephony.TelephonyManager
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel

class MainActivity : FlutterFragmentActivity() {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val eventChannelName2 = "com.huaband.app/events"
    private var eventSink2: EventChannel.EventSink? = null
    private lateinit var mediaBridge: MediaBridge
    private var telephony: TelephonyManager? = null
    private var aclRegistered = false

    private val aclReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action != BluetoothDevice.ACTION_ACL_CONNECTED) return
            val dev = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
            } ?: return
            mainHandler.post {
                eventSink2?.success(mapOf(
                    "type" to "band_detected",
                    "mac" to dev.address
                ))
            }
        }
    }

    @Suppress("DEPRECATION")
    private val phoneListener = object : PhoneStateListener() {
        @Deprecated("Deprecated in Java")
        override fun onCallStateChanged(state: Int, phoneNumber: String?) {
            val kind = when (state) {
                TelephonyManager.CALL_STATE_RINGING -> "ringing"
                TelephonyManager.CALL_STATE_OFFHOOK -> "offhook"
                else -> "idle"
            }
            mainHandler.post {
                eventSink2?.success(mapOf(
                    "type" to "call",
                    "state" to kind,
                    "number" to (phoneNumber ?: "")
                ))
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        RfcommBridge.attach(this, flutterEngine, isUi = true)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, eventChannelName2)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink2 = events
                }

                override fun onCancel(arguments: Any?) {
                    eventSink2 = null
                }
            })

        BandNotificationListener.onNotification = { appName, title, body, key, pkg ->
            mainHandler.post {
                eventSink2?.success(mapOf(
                    "type" to "notification",
                    "app" to appName,
                    "title" to title,
                    "body" to body,
                    "key" to key,
                    "pkg" to pkg
                ))
            }
        }
        BandNotificationListener.onRemoved = { key ->
            mainHandler.post {
                eventSink2?.success(mapOf("type" to "notification_removed", "key" to key))
            }
        }

        mediaBridge = MediaBridge(this)
        mediaBridge.onTrack = { artist, title, playing, pos ->
            mainHandler.post {
                eventSink2?.success(mapOf(
                    "type" to "media",
                    "artist" to artist,
                    "title" to title,
                    "playing" to playing,
                    "position" to pos
                ))
            }
        }
        mediaBridge.start()

        if (ContextCompat.checkSelfPermission(this, Manifest.permission.READ_PHONE_STATE)
            == PackageManager.PERMISSION_GRANTED
        ) {
            try {
                telephony = getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager
                @Suppress("DEPRECATION")
                telephony?.listen(phoneListener, PhoneStateListener.LISTEN_CALL_STATE)
            } catch (_: Exception) {}
        }

        if (!aclRegistered) {
            registerReceiver(aclReceiver, IntentFilter(BluetoothDevice.ACTION_ACL_CONNECTED))
            aclRegistered = true
        }
    }

    override fun onResume() {
        super.onResume()
        RfcommBridge.uiActive = true
    }

    override fun onDestroy() {
        RfcommBridge.uiActive = false
        try {
            if (aclRegistered) {
                unregisterReceiver(aclReceiver)
                aclRegistered = false
            }
            mediaBridge.stop()
            @Suppress("DEPRECATION")
            telephony?.listen(phoneListener, PhoneStateListener.LISTEN_NONE)
        } catch (_: Exception) {}
        super.onDestroy()
    }
}
