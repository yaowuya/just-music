package com.yaowuya.just_music

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Build
import java.io.File
import java.math.BigInteger
import java.security.MessageDigest
import kotlin.math.roundToInt

/** 以原图内容的 SHA-256 为键，在应用私有目录复用缩放后的 WebP 封面。 */
internal class ArtworkCache(context: Context) {
    private val directory by lazy { File(context.filesDir, "covers-v1") }

    /** 串行调用 [read] 并解码，限制并发读标签时的内存峰值。返回缓存绝对路径，失败时返回 null。 */
    @Synchronized
    fun load(read: () -> ByteArray?): String? {
        return try {
            val bytes = read() ?: return null
            if (bytes.isEmpty()) return null
            val digest = MessageDigest.getInstance("SHA-256").digest(bytes)
            val key = BigInteger(1, digest).toString(16).padStart(64, '0')
            val target = File(directory, "$key.webp")
            if (target.length() > 0) return target.absolutePath
            val image = decode(bytes) ?: return null
            try {
                if (!directory.isDirectory && !directory.mkdirs()) return null
                val temp = File.createTempFile("art", ".tmp", directory)
                try {
                    @Suppress("DEPRECATION")
                    val format = if (Build.VERSION.SDK_INT >= 30) Bitmap.CompressFormat.WEBP_LOSSY
                        else Bitmap.CompressFormat.WEBP
                    val written = temp.outputStream().use { image.compress(format, 90, it) }
                    if (written && temp.renameTo(target)) target.absolutePath else null
                } finally {
                    temp.delete()
                }
            } finally {
                image.recycle()
            }
        } catch (_: Exception) {
            null
        } catch (_: OutOfMemoryError) {
            // 压缩字节数无法反映解码后的内存占用，分配失败时仍可尝试其他封面。
            null
        }
    }

    private fun decode(bytes: ByteArray): Bitmap? {
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
        options.inSampleSize = artSample(options.outWidth, options.outHeight) ?: return null
        options.inJustDecodeBounds = false
        val image = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options) ?: return null
        val edge = maxOf(image.width, image.height)
        if (edge <= ART_SIZE) return image
        return try {
            val scale = ART_SIZE.toDouble() / edge
            Bitmap.createScaledBitmap(
                image,
                (image.width * scale).roundToInt().coerceAtLeast(1),
                (image.height * scale).roundToInt().coerceAtLeast(1),
                true,
            )
        } finally {
            image.recycle()
        }
    }
}
