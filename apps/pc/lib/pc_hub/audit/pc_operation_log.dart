import 'dart:convert';
import 'dart:io';

/// PC 端操作日志：只记录设备生命周期关键节点，不记录联系人内容。
class PcOperationLog {
  PcOperationLog(this.file);

  final File file;

  Future<void> record({
    required String action,
    required String result,
    String? deviceId,
    String? alias,
    String? wipeId,
    String? error,
  }) async {
    final Map<String, dynamic> entry = <String, dynamic>{
      'at': DateTime.now().toUtc().toIso8601String(),
      'action': action,
      'result': result,
      if (deviceId != null && deviceId.isNotEmpty) 'deviceId': deviceId,
      if (alias != null && alias.isNotEmpty) 'alias': alias,
      if (wipeId != null && wipeId.isNotEmpty) 'wipeId': wipeId,
      if (error != null && error.isNotEmpty) 'error': error,
    };
    try {
      if (!await file.parent.exists()) {
        await file.parent.create(recursive: true);
      }
      await file.writeAsString(
        '${jsonEncode(entry)}\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {
      // 审计日志失败不能影响擦除主流程。
    }
  }
}
