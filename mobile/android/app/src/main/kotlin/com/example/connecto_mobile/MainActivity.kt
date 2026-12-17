package com.example.connecto_mobile

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var actionChannel: MethodChannel? = null

    override fun onStart() {
        super.onStart()
        IncomingNotifications.hasActivity = true
    }

    override fun onResume() {
        super.onResume()
        IncomingNotifications.foreground = true
    }

    override fun onPause() {
        IncomingNotifications.foreground = false
        super.onPause()
    }

    override fun onDestroy() {
        IncomingNotifications.hasActivity = false
        super.onDestroy()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        actionChannel?.invokeMethod("actionAvailable", null)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        IncomingNotifications.createChannels(this)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val channel = MethodChannel(messenger, "connecto/incoming_calls")
        actionChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "clear" -> {
                    call.argument<String>("id")?.let { IncomingNotifications.clear(this, it) }
                    result.success(null)
                }
                "bannerPresented" -> {
                    call.argument<String>("id")?.let { IncomingNotifications.bannerPresented(this, it) }
                    result.success(null)
                }
                "canPopUp" -> result.success(IncomingNotifications.canPopUp(this))
                "openSettings" -> {
                    val settings = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                            .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                    } else Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                    startActivity(settings)
                    result.success(null)
                }
                "takeAction" -> {
                    val id = intent.getStringExtra("connectoCallId")
                    val choice = intent.getStringExtra("connectoCallChoice")
                    intent.removeExtra("connectoCallId")
                    intent.removeExtra("connectoCallChoice")
                    result.success(if (id != null && choice != null) mapOf("id" to id, "choice" to choice) else null)
                }
                else -> result.notImplemented()
            }
        }
        val segmenter = HeadSegmentation(applicationContext)
        MethodChannel(
            messenger,
            "connecto/head_segmentation",
            io.flutter.plugin.common.StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "segment" -> {
                        val bytes = requireNotNull(call.argument<ByteArray>("frame"))
                        val width = requireNotNull(call.argument<Int>("width"))
                        val height = requireNotNull(call.argument<Int>("height"))
                        result.success(segmenter.segment(bytes, width, height))
                    }
                    "close" -> {
                        segmenter.close()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                result.error("segmentation_failed", "Could not process the frame.", null)
            }
        }
    }
}
