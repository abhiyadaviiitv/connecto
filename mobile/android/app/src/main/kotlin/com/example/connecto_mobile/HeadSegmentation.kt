package com.example.connecto_mobile

import android.content.Context
import android.graphics.Bitmap
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.framework.image.ByteBufferExtractor
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.vision.imagesegmenter.ImageSegmenter

internal class HeadSegmentation(private val context: Context) {
    private var segmenter: ImageSegmenter? = null

    fun segment(frame: ByteArray, width: Int, height: Int): Map<String, Any> {
        require(width == 360 && height == 480 && frame.size == width * height * 3 / 2)
        val model = segmenter ?: createSegmenter().also { segmenter = it }
        val bitmap = i420ToBitmap(frame, width, height)
        val image = BitmapImageBuilder(bitmap).build()
        try {
            val mask = model.segment(image).categoryMask().orElseThrow()
            try {
                val buffer = ByteBufferExtractor.extract(mask).duplicate()
                buffer.rewind()
                val categories = ByteArray(mask.width * mask.height)
                buffer.get(categories)
                return mapOf("width" to mask.width, "height" to mask.height, "pixels" to categories)
            } finally {
                mask.close()
            }
        } finally {
            image.close()
            bitmap.recycle()
        }
    }

    fun close() {
        segmenter?.close()
        segmenter = null
    }

    private fun createSegmenter(): ImageSegmenter {
        val options = ImageSegmenter.ImageSegmenterOptions.builder()
            .setBaseOptions(BaseOptions.builder().setModelAssetPath("selfie_multiclass.tflite").build())
            .setOutputCategoryMask(true)
            .setOutputConfidenceMasks(false)
            .build()
        return ImageSegmenter.createFromOptions(context, options)
    }

    private fun i420ToBitmap(frame: ByteArray, width: Int, height: Int): Bitmap {
        val area = width * height
        val pixels = IntArray(area)
        for (y in 0 until height) {
            for (x in 0 until width) {
                val i = y * width + x
                val uv = (y / 2) * (width / 2) + x / 2
                val luma = ((frame[i].toInt() and 255) - 16).coerceAtLeast(0)
                val u = (frame[area + uv].toInt() and 255) - 128
                val v = (frame[area + area / 4 + uv].toInt() and 255) - 128
                val r = ((298 * luma + 409 * v + 128) shr 8).coerceIn(0, 255)
                val g = ((298 * luma - 100 * u - 208 * v + 128) shr 8).coerceIn(0, 255)
                val b = ((298 * luma + 516 * u + 128) shr 8).coerceIn(0, 255)
                pixels[i] = (255 shl 24) or (r shl 16) or (g shl 8) or b
            }
        }
        return Bitmap.createBitmap(pixels, width, height, Bitmap.Config.ARGB_8888)
    }
}
