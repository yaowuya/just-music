package com.yaowuya.just_music

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.Result
import io.flutter.plugin.common.PluginRegistry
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

// The audio service reuses its engine. Keep the pending result across activity recreation,
// but never retain an old Activity or register a second handler on the same engine.
private class MusicFilesPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler,
    PluginRegistry.ActivityResultListener, PluginRegistry.RequestPermissionsResultListener {
    private companion object {
        const val FILES = 0x4d01
        const val TREE = 0x4d02
        const val LYRICS = 0x4d03
        const val NOTIFICATIONS = 0x4d04
        const val BATCH_SIZE = 4
    }

    private lateinit var channel: MethodChannel
    private lateinit var importer: SafImporter
    private lateinit var metadata: TrackMetadata
    private var binding: ActivityPluginBinding? = null
    private var pending: Pair<Int, Result>? = null
    private val io = Executors.newSingleThreadExecutor()
    private val workers = Executors.newFixedThreadPool(BATCH_SIZE)

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val context = binding.applicationContext
        importer = SafImporter(context.contentResolver)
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

    /** 标签批次最多 [BATCH_SIZE] 首，按输入顺序返回。仅当非空批次全部失去读权限时上报批次权限错误。 */
    override fun onMethodCall(call: MethodCall, result: Result) {
        when (call.method) {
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

    private fun launch(request: Int, result: Result) {
        val activity = binding?.activity ?: return result.error("activity", "请返回应用后重试", null)
        if (pending != null) return result.error("busy", "请先完成当前选择", null)
        pending = request to result
        try {
            if (request == NOTIFICATIONS) {
                if (Build.VERSION.SDK_INT >= 33 &&
                    activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                ) {
                    activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), request)
                } else {
                    pending = null
                    result.success(null)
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

    /** 只通知 Flutter 本次通知权限请求已结束，返回成功不代表用户已授权。 */
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray): Boolean {
        val (request, result) = pending ?: return false
        if (request != NOTIFICATIONS || requestCode != request) return false
        pending = null
        result.success(null)
        return true
    }

    /** 仅接收当前选择器的结果。取消时向 Flutter 回传 null，有效选择交给后台线程读取。 */
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        val (request, result) = pending ?: return false
        if (request != requestCode || request == NOTIFICATIONS) return false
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
