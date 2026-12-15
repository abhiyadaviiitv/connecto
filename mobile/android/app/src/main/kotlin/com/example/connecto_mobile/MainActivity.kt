package com.example.connecto_mobile

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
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
