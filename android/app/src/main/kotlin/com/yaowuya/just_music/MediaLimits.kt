package com.yaowuya.just_music

import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException

internal const val MAX_EMBEDDED_BYTES = 8 * 1024 * 1024
internal const val ART_SIZE = 720

/** 提供方报告的大小可能缺失或过期，最多多读一个字节探测超限。超限时抛出 [IOException]，流由调用方关闭。 */
internal fun InputStream.readLimited(limit: Int): ByteArray {
    val output = ByteArrayOutputStream()
    val buffer = ByteArray(16 * 1024)
    while (true) {
        val remaining = limit - output.size()
        val count = read(buffer, 0, minOf(remaining + 1, buffer.size))
        if (count < 0) return output.toByteArray()
        if (count == 0 || count > remaining) throw IOException("文件过大或无法读取")
        output.write(buffer, 0, count)
    }
}

/** 按 BOM 识别 UTF-16，否则依次尝试 UTF-8 和 GB18030。空白或含异常控制字符的歌词会抛出 [IOException]。 */
internal fun decodeLyrics(bytes: ByteArray): String {
    val input = ByteBuffer.wrap(bytes)
    val bom = if (bytes.size >= 2) input.getShort(0).toInt() and 0xffff else 0
    val text = if (bom == 0xfeff || bom == 0xfffe) {
        Charsets.UTF_16.newDecoder().decode(input).toString()
    } else {
        try {
            Charsets.UTF_8.newDecoder().decode(input).toString()
        } catch (_: CharacterCodingException) {
            charset("GB18030").newDecoder().decode(ByteBuffer.wrap(bytes)).toString()
        }
    }.removePrefix("\uFEFF")
    if (text.isBlank() || text.any { it.isISOControl() && it !in "\r\n\t" }) {
        throw IOException("歌词文件无效")
    }
    return text
}

/** 原图尺寸无效或像素超限时返回 null，否则返回二次幂采样倍数，限制缩放前的位图内存占用。 */
internal fun artSample(width: Int, height: Int): Int? {
    if (width !in 1..32768 || height !in 1..32768 || width.toLong() * height > 64_000_000L) {
        return null
    }
    var sample = 1
    while (maxOf(width, height) / sample >= 2 * ART_SIZE) sample *= 2
    return sample
}
