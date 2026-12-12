package com.yaowuya.just_music

import java.io.EOFException
import java.io.IOException
import java.nio.ByteBuffer

/**
 * 在指定资源区间内提取 ID3、FLAC 或 MP4 内嵌图，缺图、超限或发生 [IOException] 时返回 null。
 * 解析偏移相对资源起点，[readAt] 按文件绝对位置读取，避免移动共享游标，并可跳过媒体数据直达尾部 moov。
 */
internal fun readEmbeddedArt(
    start: Long,
    length: Long,
    readAt: (Long, ByteArray, Int, Int) -> Int,
): ByteArray? {
    if (start < 0 || length < 8 || length > Long.MAX_VALUE - start) return null
    return try {
        EmbeddedArtReader(start, length, readAt).read()
    } catch (_: IOException) {
        null
    }
}

private val coverPath = listOf("moov", "udta", "meta", "ilst", "covr", "data")

private class EmbeddedArtReader(
    private val start: Long,
    private val length: Long,
    private val readAt: (Long, ByteArray, Int, Int) -> Int,
) {
    private val buffer = ByteArray(4096)
    private val numbers = ByteBuffer.wrap(buffer)
    private var headersLeft = 4096 // Bound work even for a corrupt file full of tiny frames.

    private fun fill(pos: Long, bytes: ByteArray, size: Int) {
        var done = 0
        while (done < size) {
            val count = readAt(start + pos + done, bytes, done, size - done)
            if (count <= 0 || count > size - done) throw EOFException()
            done += count
        }
    }

    private fun header(pos: Long, size: Int, end: Long) {
        if (--headersLeft < 0 || pos < 0 || end - pos < size) throw EOFException()
        fill(pos, buffer, size)
    }

    private fun byte(i: Int) = buffer[i].toInt() and 255
    private fun uint(i: Int = 0) = numbers.getInt(i).toLong() and 0xffff_ffffL
    private fun type(i: Int) = String(buffer, i, 4, Charsets.ISO_8859_1)

    private fun image(pos: Long, end: Long): ByteArray? {
        val size = end - pos
        if (size !in 1L..MAX_EMBEDDED_BYTES.toLong()) return null
        return ByteArray(size.toInt()).also { fill(pos, it, it.size) }
    }

    fun read(): ByteArray? {
        header(0, 8, length)
        return when {
            type(0).startsWith("ID3") -> id3()
            type(0) == "fLaC" -> flac()
            type(4) in listOf("ftyp", "moov", "mdat", "free", "skip", "wide") -> mp4(0, length, 0)
            else -> null
        }
    }

    private fun syncSafe(i: Int): Long {
        var value = 0L
        for (j in i until i + 4) {
            if (byte(j) > 127) throw IOException("Invalid synchsafe integer")
            value = (value shl 7) or byte(j).toLong()
        }
        return value
    }

    private fun id3(): ByteArray? {
        header(0, 10, length)
        val version = byte(3)
        val flags = byte(5)
        // Tag-wide unsynchronisation in v2.3 invalidates the stored frame offsets.
        if (version !in 3..4 || (version == 3 && flags and 0x80 != 0)) return null
        val end = 10 + syncSafe(6)
        if (end > length) return null
        var pos = 10L
        if (flags and 0x40 != 0) {
            header(pos, 4, end)
            val extended = if (version == 3) uint() + 4 else syncSafe(0)
            if (extended < 6 || extended > end - pos) return null
            pos += extended
        }
        while (end - pos >= 10) {
            header(pos, 10, end)
            if (byte(0) == 0) break // Padding
            val size = if (version == 3) uint(4) else syncSafe(4)
            val format = byte(9)
            pos += 10
            if (size > end - pos) return null
            val next = pos + size
            val compressedOrEncrypted = if (version == 3) 0xc0 else 0x0c
            if (type(0) == "APIC" && format and compressedOrEncrypted == 0) {
                val groupFlag = if (version == 3) 0x20 else 0x40
                if (format and groupFlag != 0) pos++
                if (version == 4 && format and 1 != 0) pos += 4 // Data length indicator
                val unsync = version == 4 && (flags and 0x80 != 0 || format and 2 != 0)
                apic(pos, next)?.let { return if (unsync) deUnsync(it) else it }
            }
            pos = next
        }
        return null
    }

    private fun apic(pos: Long, end: Long): ByteArray? {
        // Limit MIME + description scanning independently of the image size. UTF-16
        // terminators must be aligned relative to the start of the description.
        val size = end - pos
        if (size !in 5L..(MAX_EMBEDDED_BYTES + buffer.size).toLong()) return null
        // If the terminator occurs before the minimum required prefix, the image
        // is too large. Otherwise most covers need just a short prefix read.
        val max = minOf(size.toInt(), buffer.size)
        val minimum = size.toInt() - MAX_EMBEDDED_BYTES
        var n = if (minimum > 1) minimum - 1 else minOf(64, max)
        while (true) {
            header(pos, n, end)
            apicPrefix(n)?.let { return image(pos + it, end) }
            if (n == max) return null
            n = max
        }
    }

    private fun apicPrefix(n: Int): Int? {
        val width = when (byte(0)) {
            0, 3 -> 1
            1, 2 -> 2
            else -> return null
        }
        val mimeEnd = (1 until n).firstOrNull { byte(it) == 0 } ?: return null
        if (mimeEnd == 4 && type(1) == "-->\u0000") return null // Linked picture
        var i = mimeEnd + 2 // Skip MIME terminator and picture type.
        while (i <= n - width) {
            if (byte(i) == 0 && (width == 1 || byte(i + 1) == 0)) return i + width
            i += width
        }
        return null
    }

    private fun deUnsync(bytes: ByteArray): ByteArray {
        var written = 0
        var i = 0
        while (i < bytes.size) {
            val b = bytes[i++]
            bytes[written++] = b
            if (b == (-1).toByte() && i < bytes.size && bytes[i] == 0.toByte()) i++
        }
        return if (written == bytes.size) bytes else bytes.copyOf(written)
    }

    private fun flac(): ByteArray? {
        var pos = 4L
        while (length - pos >= 4) {
            header(pos, 4, length)
            val block = byte(0)
            val size = uint() and 0xff_ffffL
            pos += 4
            if (size > length - pos) return null
            val next = pos + size
            if (block and 0x7f == 6) picture(pos, next)?.let { return it }
            if (block and 0x80 != 0) break // Audio frames follow the last metadata block.
            pos = next
        }
        return null
    }

    private fun picture(pos: Long, end: Long): ByteArray? {
        header(pos, 8, end) // Picture type and MIME length
        val mime = uint(4)
        if (mime > end - pos - 8) return null
        val description = pos + 8 + mime
        header(description, 4, end)
        val size = uint()
        if (size > end - description - 24) return null
        val data = description + 4 + size + 16 // Width, height, bit depth, palette size
        header(data, 4, end)
        if (uint() != end - data - 4) return null
        return image(data + 4, end)
    }

    private fun mp4(from: Long, end: Long, depth: Int): ByteArray? {
        var pos = from
        while (end - pos >= 8) {
            header(pos, 8, end)
            val name = type(4)
            var body = pos + 8
            val size = when (val short = uint()) {
                0L -> end - pos
                1L -> {
                    header(body, 8, end)
                    body += 8
                    numbers.getLong(0)
                }
                else -> short
            }
            if (size < body - pos || size > end - pos) return null
            val next = pos + size
            // Both moov/meta and moov/udta/meta occur in M4A files.
            val level = if (depth == 1 && name == "meta") 2 else depth
            if (name == coverPath[level]) {
                if (name == "data") {
                    if (next - body > 8) image(body + 8, next)?.let { return it } // Type and locale
                } else {
                    if (name == "meta") {
                        if (next - body < 4) return null
                        body += 4 // FullBox version and flags
                    }
                    mp4(body, next, level + 1)?.let { return it }
                }
            }
            pos = next
        }
        return null
    }
}
