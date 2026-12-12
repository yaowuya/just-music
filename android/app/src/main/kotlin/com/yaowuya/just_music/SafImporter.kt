package com.yaowuya.just_music

import android.content.ContentResolver
import android.content.Intent
import android.database.Cursor
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import java.io.IOException
import java.util.ArrayDeque

/** 仅接受带提供方标识的 content URI，实际读取权限由系统在访问时校验。 */
internal fun contentUri(value: String): Uri = Uri.parse(value).also {
    require(it.scheme == ContentResolver.SCHEME_CONTENT && !it.authority.isNullOrBlank())
}

/** 通过系统存储访问框架保留读权限并生成曲目索引，调用方应在工作线程执行扫描。 */
internal class SafImporter(private val resolver: ContentResolver) {
    private val columns = arrayOf(
        Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE,
        Document.COLUMN_SIZE, Document.COLUMN_LAST_MODIFIED,
    )

    private fun persist(uri: Uri) {
        resolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }

    private data class Folder(val provider: String?, val parent: String, val label: String)

    /** 对可读的音频和配套文件逐项保留权限。部分失败时返回可导入的曲目，无曲目时才抛出已记录的异常。 */
    fun files(uris: List<Uri>): Map<String, Any> {
        val groups = linkedMapOf<Folder, MutableList<ImportFile>>()
        var failure: Exception? = null
        for (uri in uris.distinct()) {
            try {
                val (id, file) = query(uri) { cursor ->
                    if (!cursor.moveToFirst()) return@query null
                    val id = cursor.string(Document.COLUMN_DOCUMENT_ID).ifBlank { uri.lastPathSegment.orEmpty() }
                    id to cursor.file(uri)
                } ?: continue
                if (!file.isAudio && !file.isSidecar) continue
                // A provider may allow a query but deny opening the file. Isolate that failure
                // here so a later metadata batch containing only that file cannot abort the pick.
                resolver.openAssetFileDescriptor(uri, "r")?.close() ?: throw IOException("无法读取所选文件")
                persist(uri)
                val parent = fileGroup(uri.authority, id) ?: file.uri
                val folder = Folder(uri.authority, parent, fileParent(id))
                groups.getOrPut(folder) { mutableListOf() }.add(file)
            } catch (error: Exception) {
                if (failure == null || error is SecurityException) failure = error
            }
        }
        val tracks = groups.flatMap { (folder, files) -> tracksInFolder(folder.label, files) }
        if (tracks.isEmpty()) failure?.let { throw it }
        return mapOf("tree" to "", "name" to "本地文件", "tracks" to tracks)
    }

    /** 按文档 ID 去重并扫描整棵目录树。[picked] 为真时持久化新授权，重扫时若缺少原读权限则抛出 [SecurityException]。 */
    fun tree(uri: Uri, picked: Boolean): Map<String, Any> {
        val root = DocumentsContract.getTreeDocumentId(uri)
        if (picked) {
            persist(uri)
        } else if (resolver.persistedUriPermissions.none { it.uri == uri && it.isReadPermission }) {
            throw SecurityException("文件夹授权已失效")
        }
        val rootUri = DocumentsContract.buildDocumentUriUsingTree(uri, root)
        val name = query(rootUri) { cursor ->
            if (!cursor.moveToFirst()) throw IOException("所选文件夹已不存在")
            cursor.string(Document.COLUMN_DISPLAY_NAME).ifBlank { "本地文件夹" }
        }
        val pending = ArrayDeque<Pair<String, String>>()
        val visited = hashSetOf(root)
        val tracks = mutableListOf<Map<String, Any>>()
        pending.add(root to "")
        while (pending.isNotEmpty()) {
            val (directory, path) = pending.removeFirst()
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(uri, directory)
            val files = mutableListOf<ImportFile>()
            query(children) { cursor ->
                while (cursor.moveToNext()) {
                    val id = cursor.string(Document.COLUMN_DOCUMENT_ID)
                    if (id.isBlank() || !visited.add(id)) continue
                    if (cursor.string(Document.COLUMN_MIME_TYPE) == Document.MIME_TYPE_DIR) {
                        val label = cursor.string(Document.COLUMN_DISPLAY_NAME)
                        pending.add(id to if (path.isEmpty()) label else "$path/$label")
                    } else {
                        files.add(cursor.file(DocumentsContract.buildDocumentUriUsingTree(uri, id)))
                    }
                }
            }
            tracks.addAll(tracksInFolder(path, files))
        }
        return mapOf("tree" to uri.toString(), "name" to name, "tracks" to tracks)
    }

    private fun <T> query(uri: Uri, read: (Cursor) -> T): T {
        val result = try {
            resolver.query(uri, columns, null, null, null)
        } catch (_: IllegalArgumentException) {
            // Some document providers only support their own default projection.
            resolver.query(uri, null, null, null, null)
        } ?: throw IOException("无法读取所选文件或目录")
        return result.use { cursor ->
            // An incomplete listing must not turn a previously indexed tree into an empty one.
            if (cursor.extras.getBoolean(DocumentsContract.EXTRA_LOADING) ||
                cursor.extras.getString(DocumentsContract.EXTRA_ERROR) != null
            ) throw IOException("文件夹尚未就绪，请稍后重试")
            read(cursor)
        }
    }

    private fun Cursor.string(column: String): String =
        getColumnIndex(column).takeIf { it >= 0 }?.let { getString(it) }.orEmpty()

    private fun Cursor.number(column: String): Long =
        getColumnIndex(column).takeIf { it >= 0 && !isNull(it) }?.let { getLong(it).coerceAtLeast(0) } ?: 0L

    private fun Cursor.file(uri: Uri) = ImportFile(
        uri = uri.toString(),
        name = string(Document.COLUMN_DISPLAY_NAME).ifBlank {
            uri.lastPathSegment.orEmpty().substringAfterLast('/').substringAfterLast(':')
        },
        bytes = number(Document.COLUMN_SIZE),
        mtime = number(Document.COLUMN_LAST_MODIFIED),
        mime = string(Document.COLUMN_MIME_TYPE),
    )
}
