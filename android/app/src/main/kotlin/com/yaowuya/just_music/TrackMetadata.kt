package com.yaowuya.just_music

import android.content.Context
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.system.Os
import java.io.IOException

/** 在工作线程读取本地音频标签及配套文件，将可用封面写入应用私有缓存。 */
internal class TrackMetadata(private val context: Context) {
    private val resolver = context.contentResolver
    private val artwork = ArtworkCache(context)

    /** 限量读取并解码所选歌词，超限或文本无效时抛出 [IOException]，权限错误向调用方传递。 */
    fun lyrics(uri: Uri): String {
        val bytes = resolver.openInputStream(uri)?.use { it.readLimited(MAX_LYRICS_BYTES) }
            ?: throw IOException("无法读取歌词")
        return decodeLyrics(bytes)
    }

    /** 根据索引行的 uri 读取标签。读取失败时保留回退值，以 error 区分权限与元数据错误，仍尝试配图和歌词。 */
    fun read(track: Map<String, Any?>): Map<String, Any> {
        val uri = track["uri"] as? String ?: ""
        val fallback = (track["title"] as? String)?.takeIf { it.isNotBlank() } ?: "未知歌曲"
        val row = mutableMapOf<String, Any>(
            "uri" to uri, "title" to fallback, "artist" to "未知艺人",
            "album" to "", "albumArtist" to "", "durationMs" to 0L, "lyrics" to "",
        )
        var embedded: String? = null
        try {
            val reader = MediaMetadataRetriever()
            try {
                // Opening the descriptor ourselves preserves permission failures from the provider.
                val asset = resolver.openAssetFileDescriptor(contentUri(uri), "r")
                    ?: throw IOException("无法读取音频")
                asset.use {
                    // Pipes and providers without a usable length fall back to the sidecars.
                    embedded = artwork.load {
                        readEmbeddedArt(asset.startOffset, asset.length) { pos, bytes, offset, count ->
                            Os.pread(asset.fileDescriptor, bytes, offset, count, pos)
                        }
                    }
                    if (it.declaredLength < 0) reader.setDataSource(it.fileDescriptor)
                    else reader.setDataSource(it.fileDescriptor, it.startOffset, it.declaredLength)
                }
                fun tag(key: Int) = reader.extractMetadata(key)?.trim()
                    ?.takeUnless { it.equals("<unknown>", ignoreCase = true) }.orEmpty()
                val albumArtist = tag(MediaMetadataRetriever.METADATA_KEY_ALBUMARTIST)
                row["title"] = tag(MediaMetadataRetriever.METADATA_KEY_TITLE).ifBlank { fallback }
                row["artist"] = tag(MediaMetadataRetriever.METADATA_KEY_ARTIST)
                    .ifBlank { albumArtist }.ifBlank { "未知艺人" }
                // An empty album distinguishes untagged singles from tagged albums in Dart.
                row["album"] = tag(MediaMetadataRetriever.METADATA_KEY_ALBUM)
                row["albumArtist"] = albumArtist
                row["durationMs"] = tag(MediaMetadataRetriever.METADATA_KEY_DURATION)
                    .toLongOrNull()?.coerceAtLeast(0) ?: 0L
            } finally {
                try {
                    reader.release()
                } catch (_: Exception) {
                    // Keep the tags if a damaged file fails during native teardown.
                }
            }
        } catch (_: SecurityException) {
            row["error"] = "permission"
        } catch (_: Exception) {
            row["error"] = "metadata"
        }

        val (path, source) = selectCover(track, embedded) { image ->
            artwork.load {
                resolver.openInputStream(contentUri(image))?.use { it.readLimited(MAX_EXTERNAL_BYTES) }
            }
        }
        row["art"] = path
        row["artSource"] = source
        val lrc = track["lrc"] as? String
        if (lrc != null) {
            try {
                row["lyrics"] = lyrics(contentUri(lrc))
            } catch (_: Exception) {
                // An optional sidecar should never discard a readable audio track.
            }
        }
        return row
    }
}

/** 按内嵌图、同名图、目录图的顺序选取首个可用路径和来源。每个外部 URI 只试一次，空路径交由 Flutter 生成封面。 */
internal fun selectCover(
    track: Map<String, Any?>,
    embedded: String?,
    load: (String) -> String?,
): Pair<String, String> {
    if (embedded != null) return embedded to "内嵌封面"
    val tried = mutableSetOf<String>()
    for ((key, source) in listOf("sameArt" to "同名图片", "folderArt" to "文件夹配图")) {
        val candidates = track[key] as? List<*> ?: continue
        for (uri in candidates) {
            if (uri !is String || !tried.add(uri)) continue
            val path = load(uri) ?: continue
            return path to source
        }
    }
    return "" to "自动生成"
}
