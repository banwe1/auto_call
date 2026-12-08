package com.uglyduckling.autocall

import android.app.Activity
import android.content.ContentValues
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * 客户资料 xlsx 导出桥。
 *
 * 通道：`auto_call/export`，方法 `saveXlsx`（bytes / fileName）。
 * - Android 10+：通过 MediaStore 写入「下载/自动拨号」，无需存储权限；
 * - Android 9 及以下：写入应用专属外部目录（Downloads/自动拨号），免权限。
 *
 * 字节只作为文件内容写入，不在原生侧解析或执行。
 */
class ExportBridge(
    private val activity: Activity,
    messenger: BinaryMessenger
) : MethodChannel.MethodCallHandler {

    companion object {
        private const val CHANNEL = "auto_call/export"
        private const val MIME_XLSX =
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        private const val SUB_DIR = "自动拨号"
    }

    private val channel = MethodChannel(messenger, CHANNEL)

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "saveXlsx") {
            result.notImplemented()
            return
        }
        val bytes = call.argument<ByteArray>("bytes")
        val fileName = call.argument<String>("fileName") ?: "customers.xlsx"
        if (bytes == null || bytes.isEmpty()) {
            result.error("INVALID_ARGUMENT", "empty bytes", null)
            return
        }
        // 写文件放到后台线程，完成后回主线程返回结果
        Thread {
            val saved = try {
                save(bytes, fileName)
            } catch (e: Exception) {
                null
            }
            activity.runOnUiThread {
                if (saved == null) {
                    result.error("IO_ERROR", "save failed", null)
                } else {
                    result.success(saved)
                }
            }
        }.start()
    }

    /** 返回给 Dart 的保存位置（用于提示），失败返回 null */
    private fun save(bytes: ByteArray, fileName: String): String? {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = activity.contentResolver
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, MIME_XLSX)
                put(
                    MediaStore.Downloads.RELATIVE_PATH,
                    "${Environment.DIRECTORY_DOWNLOADS}/$SUB_DIR"
                )
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val uri = resolver.insert(
                MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                values
            ) ?: return null
            val stream = resolver.openOutputStream(uri) ?: return null
            stream.use { it.write(bytes) }
            values.clear()
            values.put(MediaStore.Downloads.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            return "下载/$SUB_DIR/$fileName"
        }

        val baseDir = activity.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)
            ?: activity.filesDir
        val outDir = File(baseDir, SUB_DIR).apply { mkdirs() }
        val file = File(outDir, fileName)
        file.writeBytes(bytes)
        return file.absolutePath
    }
}
