package com.huaband.app

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.util.Log
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.atomic.AtomicReference

/**
 * Process-wide owner of the single RFCOMM SPP socket to the band.
 *
 * Both the foreground UI [FlutterEngine] and the headless [BandLinkService]
 * [FlutterEngine] attach to this bridge. [uiActive] prevents the background loop
 * from fighting the UI over the band's single RFCOMM channel.
 */
object RfcommBridge {
    private const val TAG = "HuaBandRFCOMM"
    private const val METHOD_CHANNEL = "com.huaband.app/rfcomm"
    private const val EVENT_CHANNEL = "com.huaband.app/rfcomm_rx"

    private val executor = Executors.newSingleThreadExecutor()
    private val writeExecutor = Executors.newSingleThreadExecutor()
    private val closeExecutor = Executors.newSingleThreadExecutor()
    private val timeoutExecutor = Executors.newSingleThreadScheduledExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val connectGen = AtomicLong(0)

    @Volatile
    var uiActive: Boolean = false

    @Volatile
    private var socket: BluetoothSocket? = null

    @Volatile
    private var connectingSocket: BluetoothSocket? = null

    @Volatile
    private var inStream: InputStream? = null

    @Volatile
    private var outStream: OutputStream? = null

    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    private var ringtone: android.media.Ringtone? = null

    fun attach(context: Context, engine: FlutterEngine, isUi: Boolean) {
        val appCtx = context.applicationContext
        if (isUi) uiActive = true

        EventChannel(engine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    if (isUi || !uiActive) {
                        eventSink = events
                    }
                }

                override fun onCancel(arguments: Any?) {
                    if (isUi || !uiActive) {
                        eventSink = null
                    }
                }
            })

        MethodChannel(engine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isUiActive" -> {
                        result.success(uiActive)
                    }
                    "isBluetoothEnabled" -> {
                        val on = try {
                            val mgr = appCtx.getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager
                            mgr.adapter?.isEnabled == true
                        } catch (_: Exception) {
                            false
                        }
                        result.success(on)
                    }
                    "isBonded" -> {
                        val mac = call.argument<String>("mac") ?: ""
                        val ok = try {
                            val mgr = appCtx.getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager
                            mgr.adapter?.bondedDevices?.any {
                                it.address.equals(mac, ignoreCase = true)
                            } ?: false
                        } catch (_: Exception) {
                            false
                        }
                        result.success(ok)
                    }
                    "notificationsEnabled" -> {
                        result.success(BandNotificationListener.isEnabled(appCtx))
                    }
                    "openNotificationSettings" -> {
                        val i = Intent("android.settings.ACTION_NOTIFICATION_LISTENER_SETTINGS")
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        appCtx.startActivity(i)
                        result.success(true)
                    }
                    "getInstalledApps" -> {
                        Thread {
                            val pm = appCtx.packageManager
                            val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
                            val apps = pm.queryIntentActivities(intent, 0)
                                .mapNotNull { ri ->
                                    val pkg = ri.activityInfo?.packageName ?: return@mapNotNull null
                                    val label = ri.loadLabel(pm).toString()
                                    mapOf("pkg" to pkg, "name" to label)
                                }
                                .distinctBy { it["pkg"] }
                                .sortedBy { it["name"]?.lowercase() }
                            mainHandler.post { result.success(apps) }
                        }.start()
                    }
                    "isIgnoringBatteryOptimizations" -> {
                        val pm = appCtx.getSystemService(Context.POWER_SERVICE) as PowerManager
                        result.success(pm.isIgnoringBatteryOptimizations(appCtx.packageName))
                    }
                    "requestIgnoreBatteryOptimizations" -> {
                        try {
                            val i = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                                data = Uri.parse("package:${appCtx.packageName}")
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            appCtx.startActivity(i)
                        } catch (_: Exception) {}
                        result.success(true)
                    }
                    "startRing" -> {
                        val am = appCtx.getSystemService(Context.AUDIO_SERVICE) as android.media.AudioManager
                        try {
                            am.ringerMode = android.media.AudioManager.RINGER_MODE_NORMAL
                            val uri = android.media.RingtoneManager
                                .getDefaultUri(android.media.RingtoneManager.TYPE_ALARM)
                                ?: android.media.RingtoneManager.getDefaultUri(
                                    android.media.RingtoneManager.TYPE_RINGTONE
                                )
                            ringtone = android.media.RingtoneManager.getRingtone(appCtx, uri)
                            ringtone?.play()
                        } catch (e: Exception) {
                            Log.w(TAG, "startRing failed: ${e.message}")
                        }
                        result.success(true)
                    }
                    "stopRing" -> {
                        try {
                            ringtone?.stop()
                            ringtone = null
                        } catch (_: Exception) {}
                        result.success(true)
                    }
                    "getLocation" -> {
                        if (ContextCompat.checkSelfPermission(
                                appCtx,
                                Manifest.permission.ACCESS_FINE_LOCATION
                            ) != PackageManager.PERMISSION_GRANTED &&
                            ContextCompat.checkSelfPermission(
                                appCtx,
                                Manifest.permission.ACCESS_COARSE_LOCATION
                            ) != PackageManager.PERMISSION_GRANTED
                        ) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        fetchActiveLocation(appCtx, result)
                    }
                    "connect" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                            ContextCompat.checkSelfPermission(
                                appCtx,
                                Manifest.permission.BLUETOOTH_CONNECT
                            ) != PackageManager.PERMISSION_GRANTED
                        ) {
                            result.error("NO_PERM", "BLUETOOTH_CONNECT not granted", null)
                            return@setMethodCallHandler
                        }
                        val mac = call.argument<String>("mac")
                        val uuid = call.argument<String>("uuid")
                        if (mac.isNullOrBlank() || uuid.isNullOrBlank()) {
                            result.error("BAD_ARGS", "mac and uuid are required", null)
                            return@setMethodCallHandler
                        }
                        connectRfcomm(appCtx, mac, uuid, result)
                    }
                    "write" -> {
                        val bytes = call.argument<ByteArray>("data")
                        if (bytes == null) {
                            result.error("BAD_ARGS", "data required", null)
                            return@setMethodCallHandler
                        }
                        writeRfcomm(bytes, result)
                    }
                    "startLinkService" -> {
                        try {
                            val text = call.argument<String>("text") ?: "Background sync active"
                            BandLinkService.start(appCtx, text)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("FGS", e.message, null)
                        }
                    }
                    "stopLinkService" -> {
                        BandLinkService.stop(appCtx)
                        result.success(true)
                    }
                    "disconnect" -> {
                        closeSocket()
                        result.success(null)
                    }
                    "shareImage" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val fileName = call.argument<String>("fileName") ?: "huaband-sticker.png"
                        if (bytes == null) {
                            result.error("BAD_ARGS", "bytes required", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val dir = java.io.File(appCtx.cacheDir, "stickers")
                            if (!dir.exists()) dir.mkdirs()
                            val outFile = java.io.File(dir, fileName)
                            outFile.writeBytes(bytes)
                            val uri = androidx.core.content.FileProvider.getUriForFile(
                                appCtx,
                                "${appCtx.packageName}.fileprovider",
                                outFile
                            )
                            val intent = Intent(Intent.ACTION_SEND).apply {
                                type = "image/png"
                                putExtra(Intent.EXTRA_STREAM, uri)
                                clipData = android.content.ClipData.newUri(appCtx.contentResolver, fileName, uri)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            val chooser = Intent.createChooser(intent, "Share workout sticker").apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            appCtx.startActivity(chooser)
                            result.success(outFile.absolutePath)
                        } catch (e: Exception) {
                            result.error("SHARE", e.message, null)
                        }
                    }
                    "shareFile" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val fileName = call.argument<String>("fileName") ?: "workout.fit"
                        val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                        val title = call.argument<String>("title") ?: "Export workout .fit"
                        if (bytes == null) {
                            result.error("BAD_ARGS", "bytes required", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val dir = java.io.File(appCtx.cacheDir, "stickers")
                            if (!dir.exists()) dir.mkdirs()
                            val outFile = java.io.File(dir, fileName)
                            outFile.writeBytes(bytes)
                            val uri = androidx.core.content.FileProvider.getUriForFile(
                                appCtx,
                                "${appCtx.packageName}.fileprovider",
                                outFile
                            )
                            val intent = Intent(Intent.ACTION_SEND).apply {
                                type = mimeType
                                putExtra(Intent.EXTRA_STREAM, uri)
                                clipData = android.content.ClipData.newUri(appCtx.contentResolver, fileName, uri)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            val chooser = Intent.createChooser(intent, title).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            appCtx.startActivity(chooser)
                            result.success(outFile.absolutePath)
                        } catch (e: Exception) {
                            result.error("SHARE_FILE", e.message, null)
                        }
                    }
                    "saveToDownloads" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val fileName = call.argument<String>("fileName") ?: "workout.fit"
                        val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                        if (bytes == null) {
                            result.error("BAD_ARGS", "bytes required", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val saved = if (android.os.Build.VERSION.SDK_INT >= 29) {
                                val values = android.content.ContentValues().apply {
                                    put(android.provider.MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                                    put(android.provider.MediaStore.MediaColumns.MIME_TYPE, mimeType)
                                    put(android.provider.MediaStore.MediaColumns.RELATIVE_PATH, "Download/HuaBand")
                                    put(android.provider.MediaStore.MediaColumns.IS_PENDING, 1)
                                }
                                val resolver = appCtx.contentResolver
                                val uri = resolver.insert(android.provider.MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                                    ?: throw java.io.IOException("MediaStore insert failed")
                                resolver.openOutputStream(uri)?.use { it.write(bytes) }
                                    ?: throw java.io.IOException("openOutputStream failed")
                                values.clear()
                                values.put(android.provider.MediaStore.MediaColumns.IS_PENDING, 0)
                                resolver.update(uri, values, null, null)
                                "Download/HuaBand/$fileName"
                            } else {
                                val dir = java.io.File(
                                    android.os.Environment.getExternalStoragePublicDirectory(android.os.Environment.DIRECTORY_DOWNLOADS),
                                    "HuaBand"
                                )
                                if (!dir.exists()) dir.mkdirs()
                                val f = java.io.File(dir, fileName)
                                f.writeBytes(bytes)
                                f.absolutePath
                            }
                            result.success(saved)
                        } catch (e: Exception) {
                            result.error("SAVE_DOWNLOADS", e.message, null)
                        }
                    }
                    "openUrl" -> {
                        val url = call.argument<String>("url")
                        if (url == null) {
                            result.error("BAD_ARGS", "url required", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val intent = Intent(Intent.ACTION_VIEW, android.net.Uri.parse(url))
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            appCtx.startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("OPEN_URL", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @SuppressLint("MissingPermission")
    private fun fetchActiveLocation(context: Context, result: MethodChannel.Result) {
        val lm = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        fun toMap(loc: Location) = mapOf(
            "lat" to loc.latitude,
            "lon" to loc.longitude,
            "alt" to loc.altitude,
            "speed" to loc.speed.toDouble(),
            "bearing" to loc.bearing.toDouble(),
            "acc" to loc.accuracy.toDouble(),
            "ts" to (loc.time / 1000L)
        )

        val cached = lm.getLastKnownLocation(LocationManager.GPS_PROVIDER)
            ?: lm.getLastKnownLocation(LocationManager.NETWORK_PROVIDER)
            ?: lm.getLastKnownLocation(LocationManager.PASSIVE_PROVIDER)
        val nowMs = System.currentTimeMillis()
        if (cached != null && nowMs - cached.time < 60_000L) {
            result.success(toMap(cached))
            return
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val provider = when {
                lm.isProviderEnabled(LocationManager.FUSED_PROVIDER) -> LocationManager.FUSED_PROVIDER
                lm.isProviderEnabled(LocationManager.GPS_PROVIDER) -> LocationManager.GPS_PROVIDER
                lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER) -> LocationManager.NETWORK_PROVIDER
                else -> null
            }
            if (provider == null) {
                result.success(cached?.let(::toMap))
                return
            }
            val sig = CancellationSignal()
            var replied = false
            val timer = timeoutExecutor.schedule({
                sig.cancel()
                if (!replied) {
                    replied = true
                    mainHandler.post { result.success(cached?.let(::toMap)) }
                }
            }, 5, TimeUnit.SECONDS)
            lm.getCurrentLocation(provider, sig, executor) { loc ->
                timer.cancel(false)
                if (!replied) {
                    replied = true
                    mainHandler.post { result.success((loc ?: cached)?.let(::toMap)) }
                }
            }
        } else {
            result.success(cached?.let(::toMap))
        }
    }

    @SuppressLint("MissingPermission")
    private fun ensureBondedIfNeeded(context: Context, device: BluetoothDevice): Boolean {
        val state = device.bondState
        Log.i(TAG, "BOND_STATE initial=$state for ${device.address}")
        if (state == BluetoothDevice.BOND_BONDED) return true
        if (state == BluetoothDevice.BOND_NONE) {
            val latch = CountDownLatch(1)
            val outcome = AtomicReference(BluetoothDevice.BOND_NONE)
            val receiver = object : BroadcastReceiver() {
                override fun onReceive(ctx: Context?, intent: Intent?) {
                    if (intent?.action != BluetoothDevice.ACTION_BOND_STATE_CHANGED) return
                    val dev = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
                    } else {
                        @Suppress("DEPRECATION")
                        intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
                    }
                    if (dev?.address != device.address) return
                    val newState = intent.getIntExtra(BluetoothDevice.EXTRA_BOND_STATE, BluetoothDevice.ERROR)
                    val prevState = intent.getIntExtra(BluetoothDevice.EXTRA_PREVIOUS_BOND_STATE, BluetoothDevice.ERROR)
                    if (newState == BluetoothDevice.BOND_BONDED ||
                        (prevState == BluetoothDevice.BOND_BONDING && newState == BluetoothDevice.BOND_NONE)
                    ) {
                        outcome.set(newState)
                        latch.countDown()
                    }
                }
            }
            context.registerReceiver(receiver, IntentFilter(BluetoothDevice.ACTION_BOND_STATE_CHANGED))
            try {
                if (!device.createBond()) return false
                val ok = latch.await(30, TimeUnit.SECONDS)
                if (ok && outcome.get() == BluetoothDevice.BOND_BONDED) {
                    Thread.sleep(1200)
                    return true
                }
                return false
            } finally {
                try {
                    context.unregisterReceiver(receiver)
                } catch (_: Exception) {}
            }
        }
        return false
    }

    @SuppressLint("MissingPermission")
    private fun connectWithTimeout(sock: BluetoothSocket, timeoutMs: Long, myGen: Long) {
        if (connectGen.get() != myGen) {
            try { sock.close() } catch (_: IOException) {}
            throw IOException("RFCOMM connect superseded")
        }
        connectingSocket = sock
        val timer = timeoutExecutor.schedule({
            try { sock.close() } catch (_: IOException) {}
        }, timeoutMs, TimeUnit.MILLISECONDS)
        try {
            sock.connect()
        } finally {
            timer.cancel(false)
            if (connectingSocket === sock) connectingSocket = null
        }
    }

    @SuppressLint("MissingPermission")
    private fun connectRfcomm(
        context: Context,
        mac: String,
        uuidStr: String,
        result: MethodChannel.Result
    ) {
        // Bump generation and tear down any active/in-flight socket off the main
        // thread BEFORE queuing on the single-threaded executor.
        val myGen = closeSocketInternal()
        executor.execute {
            var replied = false
            var localSock: BluetoothSocket? = null
            try {
                if (connectGen.get() != myGen) {
                    throw IOException("RFCOMM connect superseded")
                }
                val manager = context.getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager
                val adapter: BluetoothAdapter = manager.adapter
                    ?: throw IOException("BluetoothAdapter unavailable")
                val device = adapter.getRemoteDevice(mac)
                if (!ensureBondedIfNeeded(context, device)) {
                    throw IOException("BOND_FAILED for $mac")
                }

                adapter.cancelDiscovery()
                val uuid = UUID.fromString(uuidStr)

                var sock: BluetoothSocket? = null
                var pathWon = "unknown"

                try {
                    val s = device.createRfcommSocketToServiceRecord(uuid)
                    connectWithTimeout(s, 10_000, myGen)
                    sock = s
                    pathWon = "createRfcommSocketToServiceRecord"
                } catch (e: Exception) {
                    Log.w(TAG, "SDP RFCOMM failed: ${e.message}")
                    try { sock?.close() } catch (_: IOException) {}
                    sock = null
                }

                if (sock == null && connectGen.get() == myGen) {
                    try {
                        val m = device.javaClass.getMethod("createRfcommSocket", Int::class.javaPrimitiveType)
                        val s = m.invoke(device, 1) as BluetoothSocket
                        connectWithTimeout(s, 10_000, myGen)
                        sock = s
                        pathWon = "reflection_createRfcommSocket(1)"
                    } catch (e: Exception) {
                        Log.w(TAG, "Reflection RFCOMM failed: ${e.message}")
                    }
                }

                if (sock == null && connectGen.get() == myGen) {
                    val s = device.createInsecureRfcommSocketToServiceRecord(uuid)
                    try {
                        val f = BluetoothSocket::class.java.getDeclaredField("mPort")
                        f.isAccessible = true
                        f.setInt(s, 1)
                    } catch (_: Exception) {}
                    connectWithTimeout(s, 10_000, myGen)
                    sock = s
                    pathWon = "mPort_fallback"
                }

                if (sock == null || connectGen.get() != myGen) {
                    try { sock?.close() } catch (_: IOException) {}
                    throw IOException("RFCOMM connect superseded")
                }

                Log.i(TAG, "RFCOMM connected via path=$pathWon")
                localSock = sock
                socket = sock
                inStream = sock.inputStream
                outStream = sock.outputStream

                replied = true
                mainHandler.post { result.success(pathWon) }

                val buf = ByteArray(4096)
                val input = inStream!!
                while (socket === sock && connectGen.get() == myGen) {
                    val read = input.read(buf)
                    if (read <= 0) {
                        if (socket === sock && connectGen.get() == myGen) {
                            mainHandler.post {
                                eventSink?.error("RFCOMM_EOF", "RFCOMM stream closed", null)
                            }
                        }
                        break
                    }
                    val chunk = buf.copyOf(read)
                    mainHandler.post { eventSink?.success(chunk) }
                }
            } catch (e: Exception) {
                Log.e(TAG, "RFCOMM error: ${e.message}")
                if (!replied) {
                    mainHandler.post { result.error("RFCOMM_CONN", e.message, null) }
                } else if (socket === localSock && connectGen.get() == myGen) {
                    // Only notify Dart if this session is still the active one;
                    // intentional teardown by a newer connect must stay silent.
                    mainHandler.post { eventSink?.error("RFCOMM_RX", e.message, null) }
                }
            } finally {
                if (localSock != null && socket === localSock) {
                    closeSocket()
                } else if (localSock != null) {
                    try { localSock.close() } catch (_: IOException) {}
                }
            }
        }
    }

    private fun writeRfcomm(data: ByteArray, result: MethodChannel.Result) {
        writeExecutor.execute {
            try {
                val out = outStream ?: throw IOException("RFCOMM outputStream closed")
                out.write(data)
                out.flush()
                mainHandler.post { result.success(null) }
            } catch (e: Exception) {
                mainHandler.post { result.error("RFCOMM_TX", e.message, null) }
            }
        }
    }

    fun closeSocket() {
        closeSocketInternal()
    }

    private fun closeSocketInternal(): Long {
        val gen = connectGen.incrementAndGet()
        val cs = connectingSocket
        connectingSocket = null
        val s = socket
        socket = null
        val ins = inStream
        inStream = null
        val outs = outStream
        outStream = null
        if (cs != null || ins != null || outs != null || s != null) {
            closeExecutor.execute {
                try { cs?.close() } catch (_: IOException) {}
                try { ins?.close() } catch (_: IOException) {}
                try { outs?.close() } catch (_: IOException) {}
                try { s?.close() } catch (_: IOException) {}
            }
        }
        return gen
    }
}
