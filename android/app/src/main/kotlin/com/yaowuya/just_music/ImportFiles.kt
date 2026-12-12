package com.yaowuya.just_music

// Document IDs are opaque. Only expose a relative label when a provider supplies a path.
internal fun fileParent(id: String): String = id.removePrefix("raw:")
    .removePrefix("/storage/emulated/0/").substringAfter(':').substringBeforeLast('/', "").trim('/')

// A provider alone is not a directory. Only external storage defines volume-root IDs.
internal fun fileGroup(provider: String?, id: String): String? = when {
    '/' in id -> id.substringBeforeLast('/')
    provider == "com.android.externalstorage.documents" && id.indexOf(':') > 0 -> id.substringBefore(':') + ":"
    else -> null
}

internal const val MAX_EXTERNAL_BYTES = 12 * 1024 * 1024
internal const val MAX_LYRICS_BYTES = 1024 * 1024

private val audioExtensions = setOf(
    "mp3", "flac", "m4a", "m4b", "aac", "wav", "wave", "ogg", "oga", "opus",
    "mp4", "alac", "wma", "aif", "aiff", "amr", "3gp", "webm", "mka", "ape", "mp2",
)
private val imageExtensions = listOf("jpg", "jpeg", "png", "webp", "avif")
private val folderNames = listOf("cover", "folder", "front")

/** 用于目录内配对的文档信息。大小和修改时间未知时记为 0，明确标为视频的文件不参与导入。 */
internal data class ImportFile(
    val uri: String,
    val name: String,
    val bytes: Long = 0,
    val mtime: Long = 0,
    val mime: String = "",
) {
    val stem = name.substringBeforeLast('.').ifBlank { name }
    val extension = name.substringAfterLast('.', "").lowercase()
    private val video = mime.trimStart().startsWith("video/", ignoreCase = true)
    val isSidecar = !video && (extension in imageExtensions || extension == "lrc")
    val isAudio = !video && !isSidecar &&
        (extension in audioExtensions || mime.trimStart().startsWith("audio/", ignoreCase = true))
}

// Called with one directory at a time. Never use tags or a global filename index to pair sidecars.
internal fun tracksInFolder(folder: String, files: List<ImportFile>): List<Map<String, Any>> {
    val images = files.filter { it.isSidecar && it.extension in imageExtensions && it.bytes <= MAX_EXTERNAL_BYTES }
        .sortedBy { imageExtensions.indexOf(it.extension) }
        .groupBy({ it.stem.lowercase() }, { it.uri })
    val folderArt = folderNames.flatMap { images[it].orEmpty() }.distinct()
    val lyrics = files.filter { it.isSidecar && it.extension == "lrc" && it.bytes <= MAX_LYRICS_BYTES }
        .associate { it.stem.lowercase() to it.uri }

    return files.filter { it.isAudio }.distinctBy { it.uri }.map { file ->
        val key = file.stem.lowercase()
        val sameArt = images[key].orEmpty().distinct()
        val codec = file.extension.ifBlank { file.mime.substringAfter('/') }.uppercase()
        buildMap {
            put("uri", file.uri)
            put("title", file.stem)
            put("folder", folder)
            put("codec", codec)
            put("bytes", file.bytes)
            put("mtime", file.mtime)
            if (sameArt.isNotEmpty()) put("sameArt", sameArt)
            if (folderArt.isNotEmpty()) put("folderArt", folderArt)
            lyrics[key]?.let { put("lrc", it) }
        }
    }
}
