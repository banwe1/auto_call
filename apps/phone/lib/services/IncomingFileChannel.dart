import 'package:flutter/services.dart';

/// 由「用本 App 打开 / 分享到本 App」传入的纯文本文件。
class IncomingFile {
  const IncomingFile({required this.name, required this.bytes});

  /// 文件名（仅用于提示，不参与任何路径拼接）
  final String name;

  /// 文件字节（由原生读取后直接以 ByteArray 传入，避免落盘）
  final Uint8List bytes;
}

/// 与 Android 原生 `OpenFileBridge` 通信。
///
/// 通道：`auto_call/open_file`
/// - `getPendingOpenFile`：冷启动时主动拉取（返回后原生清空）；
/// - `onOpenFile`：热启动（onNewIntent）时原生主动推送。
///
/// Web / 非 Android 平台不会收到任何消息，所有方法安全降级为 null / no-op。
class IncomingFileChannel {
  static const MethodChannel _channel = MethodChannel('auto_call/open_file');

  static IncomingFile? _parse(dynamic raw) {
    if (raw is! Map) return null;
    final dynamic bytes = raw['bytes'];
    if (bytes is! Uint8List || bytes.isEmpty) return null;
    final dynamic name = raw['name'];
    return IncomingFile(
      name: (name is String && name.isNotEmpty) ? name : 'import.txt',
      bytes: bytes,
    );
  }

  /// 冷启动：拉取原生已暂存的文件（取到后原生会清空，避免重复导入）
  static Future<IncomingFile?> getPendingOpenFile() async {
    try {
      final Map<dynamic, dynamic>? map = await _channel
          .invokeMapMethod<dynamic, dynamic>('getPendingOpenFile');
      return _parse(map);
    } catch (_) {
      return null;
    }
  }

  /// 热启动：注册原生推送回调
  static void setHandler(void Function(IncomingFile file) onFile) {
    _channel.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'onOpenFile') {
        final IncomingFile? file = _parse(call.arguments);
        if (file != null) onFile(file);
      }
      return null;
    });
  }
}
