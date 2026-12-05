package com.uglyduckling.autocall

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * 「用本 App 打开 / 分享到本 App」的纯文本（txt / csv）接收通道。
 *
 * 安全修复（Aikido #29803807）：这是有意开放的外部文本入口，处理时坚持：
 * - 只处理 ACTION_VIEW（点文件打开）与 ACTION_SEND（分享/发送）两种显式动作；
 * - 只接受 content:// 的 URI，或分享里的纯文本 extra，其它一概忽略；
 * - 单个文件限制 [MAX_BYTES]，超限直接丢弃，避免大批量/畸形文件拖垮内存；
 * - 读到的内容只作为「文本」交给 Dart 解析号码，不执行、不当作路径使用；
 * - 不落盘缓存：内容以字节直接经 MethodChannel 交给 Flutter。
 *
 * 与 Flutter 的通道 `auto_call/open_file`：
 * - getPendingOpenFile：冷启动时 Flutter 主动拉取（返回后立即清空）；
 * - onOpenFile：热启动（onNewIntent）时原生主动推送。
 * 两者同时存在，覆盖「原生先收到、Dart handler 尚未注册」的竞态。
 */
class OpenFileBridge(
    private val activity: Activity,
    messenger: BinaryMessenger
) : MethodChannel.MethodCallHandler {

    companion object {
        private const val CHANNEL = "auto_call/open_file"

        /** 单个文件大小上限（号码文本通常只有几 KB，2MB 足够且能防 DoS） */
        private const val MAX_BYTES = 2 * 1024 * 1024

        /** 分享纯文本（无附件）时使用的默认文件名 */
        private const val SHARED_TEXT_NAME = "分享文本.txt"
    }

    private val channel = MethodChannel(messenger, CHANNEL)

    /** 待 Flutter 拉取的文件（冷启动竞态兜底） */
    private var pending: Map<String, Any>? = null

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getPendingOpenFile" -> {
                result.success(pending)
                pending = null
            }
            else -> result.notImplemented()
        }
    }

    /**
     * 处理拉起本 Activity 的 Intent：判断是否携带可导入的纯文本。
     * 调用方（MainActivity）必须在 sanitizeLaunchIntent() 之前先复制一份 Intent，
     * 因为 sanitize 会清空 VIEW 的 data URI。
     */
    fun handleIntent(incoming: Intent?) {
        if (incoming == null) return
        val action = incoming.action ?: return
        if (action != Intent.ACTION_VIEW && action != Intent.ACTION_SEND) return

        // 后台线程读取，避免主线程阻塞；读完回到主线程推送
        Thread {
            val payload = extractPayload(incoming)
            if (payload != null) {
                activity.runOnUiThread {
                    pending = payload
                    channel.invokeMethod("onOpenFile", payload)
                }
            }
        }.start()
    }

    /** 从 Intent 提取 {name, bytes}；不是可导入文本时返回 null */
    private fun extractPayload(incoming: Intent): Map<String, Any>? {
        val uri: Uri? = if (incoming.action == Intent.ACTION_VIEW) {
            incoming.data
        } else {
            streamUri(incoming)
        }

        if (uri != null) {
            val scheme = uri.scheme?.lowercase()
            // 安全：只接受 content://（file:// 在新版本系统本就禁止跨 App 使用，
            // 且放行 file:// 会带来读取本 App 私有文件的 LFI 面，故直接拒绝）。
            if (scheme != "content") return null
            return readUri(uri, displayName(uri, incoming.type))
        }

        // ACTION_SEND 且没有附件 URI：读取分享的纯文本
        if (incoming.action == Intent.ACTION_SEND) {
            val text = incoming.getStringExtra(Intent.EXTRA_TEXT) ?: return null
            val bytes = text.toByteArray(Charsets.UTF_8)
            if (bytes.size > MAX_BYTES) return null
            return mapOf<String, Any>("name" to SHARED_TEXT_NAME, "bytes" to bytes)
        }
        return null
    }

    private fun streamUri(incoming: Intent): Uri? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            incoming.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            incoming.getParcelableExtra(Intent.EXTRA_STREAM)
        }
    }

    private fun readUri(uri: Uri, name: String): Map<String, Any>? {
        return try {
            // 只处理 content://，不用 FileInputStream 读取任意路径
            val input = activity.contentResolver.openInputStream(uri) ?: return null
            input.use { stream ->
                val buffer = ByteArray(8 * 1024)
                val out = java.io.ByteArrayOutputStream()
                var total = 0
                while (true) {
                    val read = stream.read(buffer)
                    if (read <= 0) break
                    total += read
                    if (total > MAX_BYTES) return null
                    out.write(buffer, 0, read)
                }
                mapOf<String, Any>("name" to name, "bytes" to out.toByteArray())
            }
        } catch (e: Exception) {
            // 无读取权限或 provider 不可用：静默放弃，Dart 侧不会弹出导入向导
            null
        }
    }

    /** 取文件的显示名（仅用于提示），失败时按扩展名兜底 */
    private fun displayName(uri: Uri, mime: String?): String {
        val fallback = if ((mime ?: "").contains("csv", ignoreCase = true)) {
            "import.csv"
        } else {
            "import.txt"
        }
        return try {
            activity.contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                val idx = cursor.getColumnIndex("_display_name")
                if (idx >= 0 && cursor.moveToFirst()) {
                    val name = cursor.getString(idx)
                    if (!name.isNullOrEmpty()) name else fallback
                } else {
                    fallback
                }
            } ?: fallback
        } catch (e: Exception) {
            fallback
        }
    }
}