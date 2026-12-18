/// 拨号控制台统一状态快照（PC / WPS 轮询 `GET /api/console/state` 用）。
///
/// `direct` / `task` 为两个独立子状态的自由结构（草稿、选机、参数、当前任务、
/// 最近命令结果）；`devices` 为共享设备快照。使用 Map 承载以便前后端字段演进，
/// 同时提供 `revision` 作为双端同步序。
class ConsoleState {
  const ConsoleState({
    required this.revision,
    this.direct = const <String, dynamic>{},
    this.task = const <String, dynamic>{},
    this.devices = const <Map<String, dynamic>>[],
    this.updatedAt,
  });

  final int revision;
  final Map<String, dynamic> direct;
  final Map<String, dynamic> task;
  final List<Map<String, dynamic>> devices;
  final DateTime? updatedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'revision': revision,
        'direct': direct,
        'task': task,
        'devices': devices,
        if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
      };

  factory ConsoleState.fromJson(Map<String, dynamic> json) {
    final Object? rawDevices = json['devices'];
    return ConsoleState(
      revision: (json['revision'] as num?)?.toInt() ?? 0,
      direct: json['direct'] is Map
          ? Map<String, dynamic>.from(json['direct'] as Map)
          : const <String, dynamic>{},
      task: json['task'] is Map
          ? Map<String, dynamic>.from(json['task'] as Map)
          : const <String, dynamic>{},
      devices: rawDevices is List
          ? rawDevices
              .whereType<Map<dynamic, dynamic>>()
              .map((Map<dynamic, dynamic> m) => Map<String, dynamic>.from(m))
              .toList(growable: false)
          : const <Map<String, dynamic>>[],
      updatedAt: DateTime.tryParse('${json['updatedAt'] ?? ''}'),
    );
  }
}

/// 控制台 action 结果：统一 `success/code/message/revision/state`。
class ConsoleActionResult {
  const ConsoleActionResult({
    required this.success,
    required this.code,
    this.message = '',
    required this.revision,
    this.state,
  });

  final bool success;
  final String code;
  final String message;
  final int revision;
  final ConsoleState? state;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'success': success,
        'code': code,
        'message': message,
        'revision': revision,
        if (state != null) 'state': state!.toJson(),
      };

  factory ConsoleActionResult.fromJson(Map<String, dynamic> json) =>
      ConsoleActionResult(
        success: json['success'] as bool? ?? false,
        code: '${json['code'] ?? ''}',
        message: '${json['message'] ?? ''}',
        revision: (json['revision'] as num?)?.toInt() ?? 0,
        state: json['state'] is Map
            ? ConsoleState.fromJson(
                Map<String, dynamic>.from(json['state'] as Map),
              )
            : null,
      );
}
