package com.yaowuya.just_music

import android.Manifest
import android.app.Activity
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.MediaStore.Audio.Media as Audio
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.Result
import io.flutter.plugin.common.PluginRegistry
import java.io.IOException
import java.util.concurrent.Callable
import java.util.concurrent.Executors

/** 为音频服务共享的 Flutter 引擎注册本地音乐导入与通知权限通道。 */
class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        if (!flutterEngine.plugins.has(MusicFilesPlugin::class.java)) {
            flutterEngine.plugins.add(MusicFilesPlugin())
        }
    }
}

/** 在共享引擎上保留待返回的请求，Activity 重建时只替换监听器，不持有旧 Activity。 */
private class MusicFilesPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler,
    PluginRegistry.ActivityResultListener, PluginRegistry.RequestPermissionsResultListener {
    private companion object {
        const val FILES = 0x4d01
        const val TREE = 0x4d02
        const val LYRICS = 0x4d03
        const val NOTIFICATIONS = 0x4d04
        const val SCAN_PHONE = 0x4d05
        const val BATCH_SIZE = 4
    }

    private lateinit var channel: MethodChannel
    private lateinit var importer: SafImporter
    private lateinit var phoneMusic: PhoneMusic
    private lateinit var metadata: TrackMetadata
    private var binding: ActivityPluginBinding? = null
    private var pending: Pair<Int, Result>? = null
    private val io = Executors.newSingleThreadExecutor()
    private val workers = Executors.newFixedThreadPool(BATCH_SIZE)

    /** 仅注册通道并保存应用级依赖，读取手机音乐的权限在手动扫描时申请。 */
    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val context = binding.applicationContext
        importer = SafImporter(context.contentResolver)
        phoneMusic = PhoneMusic(context)
        metadata = TrackMetadata(context)
        channel = MethodChannel(binding.binaryMessenger, "just_music/files")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        onDetachedFromActivity()
        io.shutdownNow()
        workers.shutdownNow()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        this.binding = binding
        binding.addActivityResultListener(this)
        binding.addRequestPermissionsResultListener(this)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        binding?.removeActivityResultListener(this)
        binding?.removeRequestPermissionsResultListener(this)
        binding = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        onAttachedToActivity(binding)
    }

    override fun onDetachedFromActivity() {
        onDetachedFromActivityForConfigChanges()
        pending?.second?.success(null)
        pending = null
    }

    /**
     * 无参 scanPhone 只在用户手动扫描时返回系统音乐索引，标签仍由 metadata 分批读取。
     * 标签批次最多 [BATCH_SIZE] 首，按输入顺序返回。仅当非空批次全部失去读权限时上报批次权限错误。
     */
    override fun onMethodCall(call: MethodCall, result: Result) {
        when (call.method) {
            "scanPhone" -> launch(SCAN_PHONE, result)
            "pickFiles" -> launch(FILES, result)
            "pickTree" -> launch(TREE, result)
            "pickLyrics" -> launch(LYRICS, result)
            "notifications" -> launch(NOTIFICATIONS, result)
            "rescan" -> background(result) {
                importer.tree(contentUri(requireNotNull(call.argument<String>("tree"))), picked = false)
            }
            "metadata" -> background(result) {
                val tracks = requireNotNull(call.argument<List<Map<String, Any?>>>("tracks"))
                require(tracks.size <= BATCH_SIZE)
                val tasks = tracks.map { track -> Callable { metadata.read(track) } }
                val rows = workers.invokeAll(tasks).map { it.get() }
                if (rows.isNotEmpty() && rows.all { it["error"] == "permission" }) throw SecurityException()
                rows
            }
            else -> result.notImplemented()
        }
    }

    /** 权限请求使用独立回调，不能被同一通道的文件选择结果消费。 */
    private fun permissionFor(request: Int): String? = when (request) {
        SCAN_PHONE -> phoneMusic.permission
        NOTIFICATIONS -> if (Build.VERSION.SDK_INT >= 33) Manifest.permission.POST_NOTIFICATIONS else null
        else -> null
    }

    private fun launch(request: Int, result: Result) {
        val activity = binding?.activity ?: return result.error("activity", "请返回应用后重试", null)
        if (pending != null) return result.error("busy", "请先完成当前选择", null)
        val permission = permissionFor(request)
        if (request == NOTIFICATIONS && permission == null) return result.success(null)
        pending = request to result
        try {
            if (permission != null) {
                if (activity.checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED) {
                    activity.requestPermissions(arrayOf(permission), request)
                } else {
                    completePermission(request, result, granted = true)
                }
                return
            }
            val intent = if (request == TREE) {
                Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).addFlags(Intent.FLAG_GRANT_PREFIX_URI_PERMISSION)
            } else {
                Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    // Many providers classify .lrc, .opus and .flac as generic binary files.
                    type = "*/*"
                    putExtra(Intent.EXTRA_ALLOW_MULTIPLE, request == FILES)
                }
            }
            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
            activity.startActivityForResult(intent, request)
        } catch (error: Exception) {
            pending = null
            fail(result, error)
        }
    }

    /** 通知只回报请求结束。音乐权限被拒绝或授权弹窗被关闭时，结束本次扫描，不再申请。 */
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray): Boolean {
        val (request, result) = pending ?: return false
        if (request != requestCode) return false
        val permission = permissionFor(request) ?: return false
        val granted = grantResults.getOrNull(permissions.indexOf(permission)) == PackageManager.PERMISSION_GRANTED
        completePermission(request, result, granted)
        return true
    }

    private fun completePermission(request: Int, result: Result, granted: Boolean) {
        pending = null
        when {
            request == NOTIFICATIONS -> result.success(null)
            !granted -> result.error("permission", "请允许读取手机音乐后重试", null)
            else -> background(result, phoneMusic::scan)
        }
    }

    /** 仅接收当前选择器的结果。取消时向 Flutter 回传 null，有效选择交给后台线程读取。 */
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        val (request, result) = pending ?: return false
        if (request != requestCode || permissionFor(request) != null) return false
        pending = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            result.success(null)
            return true
        }
        background(result) {
            val items = mutableListOf<Uri>()
            data.data?.let(items::add)
            data.clipData?.let { clip ->
                for (i in 0 until clip.itemCount) clip.getItemAt(i).uri?.let(items::add)
            }
            val first = items.firstOrNull() ?: return@background null
            require(items.all { it.scheme == "content" })
            when (request) {
                TREE -> importer.tree(first, picked = true)
                LYRICS -> metadata.lyrics(first)
                else -> importer.files(items)
            }
        }
        return true
    }

    private fun background(result: Result, block: () -> Any?) {
        io.execute {
            try {
                val value = block()
                if (!io.isShutdown) result.success(value)
            } catch (error: Exception) {
                if (!io.isShutdown) fail(result, error)
            }
        }
    }

    private fun fail(result: Result, error: Exception) {
        when (error) {
            is SecurityException -> result.error("permission", "访问权限已失效，请重新选择文件或文件夹", null)
            is IllegalArgumentException -> result.error("arguments", "文件参数无效", null)
            else -> result.error("io", "无法读取文件或文件夹，请重试", null)
        }
    }
}

/** 仅查询系统已索引的共享音乐。使用应用上下文，后台读取不依赖发起请求的 Activity。 */
private class PhoneMusic(private val context: Context) {
    val permission = if (Build.VERSION.SDK_INT >= 33) {
        Manifest.permission.READ_MEDIA_AUDIO
    } else {
        Manifest.permission.READ_EXTERNAL_STORAGE
    }
    private val collection = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
    private val cardId = Regex("[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}")

    // 只有旧版系统会访问该目录，避免逐曲向系统查询存储根目录。
    @Suppress("DEPRECATION")
    private val legacyRoot by lazy { "${Environment.getExternalStorageDirectory()}/" }

    /** 一次投影查询按游标窗口读取，不逐曲打开文件。权限变化或游标不完整时整次失败。 */
    @Suppress("DEPRECATION")
    fun scan(): Map<String, List<Map<String, Any>>> {
        checkPermission()
        val columns = arrayOf(Audio._ID, Audio.DISPLAY_NAME, Audio.MIME_TYPE, Audio.SIZE, Audio.DATE_MODIFIED) +
            if (Build.VERSION.SDK_INT >= 29) arrayOf(Audio.VOLUME_NAME, Audio.RELATIVE_PATH) else arrayOf(Audio.DATA)
        val selection = buildString {
            append("${Audio.IS_MUSIC} != 0 AND ${Audio.IS_RINGTONE} = 0")
            append(" AND ${Audio.IS_NOTIFICATION} = 0 AND ${Audio.IS_ALARM} = 0")
            if (Build.VERSION.SDK_INT >= 29) append(" AND ${Audio.IS_PENDING} = 0")
            if (Build.VERSION.SDK_INT >= 30) append(" AND ${Audio.IS_TRASHED} = 0")
        }
        val cursor = context.contentResolver.query(collection, columns, selection, null, null)
            ?: throw IOException("无法读取系统音乐库")
        val tracks = mutableListOf<Map<String, Any>>()
        cursor.use {
            if (it.extras.getBoolean(DocumentsContract.EXTRA_LOADING) ||
                it.extras.getString(DocumentsContract.EXTRA_ERROR) != null
            ) throw IOException("系统音乐库尚未就绪")
            while (it.moveToNext()) {
                if (Thread.currentThread().isInterrupted) throw InterruptedException()
                tracks.add(it.track())
            }
            if (tracks.size != it.count) throw IOException("系统音乐库读取不完整")
        }
        checkPermission()
        return mapOf("tracks" to tracks)
    }

    private fun checkPermission() {
        if (context.checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED) throw SecurityException()
    }

    private fun Cursor.track(): Map<String, Any> {
        val file = ImportFile(
            uri = ContentUris.withAppendedId(collection, getLong(getColumnIndexOrThrow(Audio._ID))).toString(),
            name = getString(getColumnIndexOrThrow(Audio.DISPLAY_NAME)).orEmpty(),
            mime = getString(getColumnIndexOrThrow(Audio.MIME_TYPE)).orEmpty(),
        )
        val (folder, volume) = location()
        return buildMap {
            put("uri", file.uri)
            put("title", file.stem.ifBlank { "未知歌曲" })
            put("folder", folder)
            put("codec", file.extension.ifBlank { file.mime.substringAfter('/') }.uppercase())
            put("bytes", getLong(getColumnIndexOrThrow(Audio.SIZE)).coerceAtLeast(0))
            // MediaStore 的修改时间为秒，文件导入与缓存使用毫秒。
            put("mtime", getLong(getColumnIndexOrThrow(Audio.DATE_MODIFIED)).coerceAtLeast(0) * 1000L)
            if (volume != null && file.name.isNotBlank()) {
                val path = if (folder.isEmpty()) file.name else "$folder/${file.name}"
                put("documentId", "$volume:$path")
            }
        }
    }

    /** 仅为主存储和可识别的存储卡构造 SAF 卷标，避免将未知卷上的同名歌曲误合并。 */
    @Suppress("DEPRECATION")
    private fun Cursor.location(): Pair<String, String?> {
        if (Build.VERSION.SDK_INT < 29) return legacyLocation(getString(getColumnIndexOrThrow(Audio.DATA)).orEmpty())
        val folder = getString(getColumnIndexOrThrow(Audio.RELATIVE_PATH)) ?: return "" to null
        val volume = getString(getColumnIndexOrThrow(Audio.VOLUME_NAME)).orEmpty()
        val id = if (volume == MediaStore.VOLUME_EXTERNAL_PRIMARY) "primary" else volume.takeIf(cardId::matches)?.uppercase()
        return folder.trim('/') to id
    }

    /** Android 7–9 只在本地剥离已知存储根目录，绝对路径不传给 Flutter。 */
    private fun legacyLocation(path: String): Pair<String, String?> {
        if (path.startsWith(legacyRoot)) return path.removePrefix(legacyRoot).substringBeforeLast('/', "") to "primary"
        if (!path.startsWith("/storage/")) return "" to null
        val relative = path.removePrefix("/storage/")
        val card = relative.substringBefore('/')
        if (!cardId.matches(card)) return "" to null
        return relative.substringAfter('/').substringBeforeLast('/', "") to card.uppercase()
    }
}
