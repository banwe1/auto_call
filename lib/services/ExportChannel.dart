import 'package:flutter/services.dart';

/// 与 Android 原生 `ExportBridge` 通信，把 xlsx 字节保存到系统「下载/自动拨号」。
///
/// 通道：`auto_call/export`，方法 `saveXlsx`（参数 bytes / fileName）。
/// 成功返回保存位置（用于提示）；Web / 桌面等无原生实现的平台返回 null。
class ExportChannel {
  static const MethodChannel _channel = MethodChannel('auto_call/export');

  static Future<String?> saveXlsx(Uint8List bytes, String fileName) async {
    if (bytes.isEmpty) return null;
    try {
      return await _channel.invokeMethod<String>('saveXlsx', <String, dynamic>{
        'bytes': bytes,
        'fileName': fileName,
      });
    } catch (_) {
      return null;
    }
  }
}
