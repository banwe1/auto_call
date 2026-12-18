/// PC ↔ 手机 联动相关消息的 DTO（纯 Dart，无 Flutter 依赖）。
///
/// 每个 DTO 只负责自身字段的编解码；`type` 字段由外层 WebSocket 消息包装时再加。

/// 单条拨号任务项。
class DialTaskItem {
  const DialTaskItem({required this.uid, required this.phone, this.name = ''});

  final String uid;
  final String phone;
  final String name;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'uid': uid,
        'phone': phone,
        'name': name,
      };

  factory DialTaskItem.fromJson(Map<String, dynamic> json) => DialTaskItem(
        uid: '${json['uid'] ?? ''}',
        phone: '${json['phone'] ?? ''}',
        name: '${json['name'] ?? ''}',
      );
}

/// 下发拨号任务（PC → 手机）。
class DialTask {
  const DialTask({
    required this.taskId,
    required this.batchName,
    required this.items,
    this.intervalSec = 0,
    this.autoStart = true,
  });

  final String taskId;
  final String batchName;
  final List<DialTaskItem> items;
  final int intervalSec;
  final bool autoStart;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'taskId': taskId,
        'batchName': batchName,
        'items': items
            .map((DialTaskItem item) => item.toJson())
            .toList(growable: false),
        'options': <String, dynamic>{
          'intervalSec': intervalSec,
          'autoStart': autoStart,
        },
      };

  factory DialTask.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> options = json['options'] is Map
        ? Map<String, dynamic>.from(json['options'] as Map)
        : <String, dynamic>{};
    final List<dynamic> rawItems =
        json['items'] is List ? json['items'] as List<dynamic> : <dynamic>[];
    return DialTask(
      taskId: '${json['taskId'] ?? ''}',
      batchName: '${json['batchName'] ?? ''}',
      items: rawItems
          .whereType<Map<dynamic, dynamic>>()
          .map(
            (Map<dynamic, dynamic> m) =>
                DialTaskItem.fromJson(Map<String, dynamic>.from(m)),
          )
          .toList(growable: false),
      intervalSec: (options['intervalSec'] as num?)?.toInt() ?? 0,
      autoStart: options['autoStart'] as bool? ?? true,
    );
  }
}

/// 拨号控制动作（暂停 / 继续 / 停止 / 下一个 / 重拨 / 按批次开始）。
class DialControl {
  const DialControl({
    required this.taskId,
    required this.action,
    this.batchId = '',
  });

  final String taskId;

  /// `pause` / `resume` / `stop` / `next` / `redial` / `start_batch`。
  final String action;

  /// `start_batch` 时指定的手机本地批次编号；其余动作为空。
  final String batchId;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'taskId': taskId,
        'action': action,
        if (batchId.isNotEmpty) 'batchId': batchId,
      };

  factory DialControl.fromJson(Map<String, dynamic> json) => DialControl(
        taskId: '${json['taskId'] ?? ''}',
        action: '${json['action'] ?? ''}',
        batchId: '${json['batchId'] ?? ''}',
      );
}

/// 单条拨号结果。
class DialResult {
  const DialResult({
    required this.phone,
    this.connected = false,
    this.durationSec = 0,
    this.seq = 0,
  });

  final String phone;
  final bool connected;
  final int durationSec;
  final int seq;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'phone': phone,
        'connected': connected,
        'durationSec': durationSec,
        'seq': seq,
      };

  factory DialResult.fromJson(Map<String, dynamic> json) => DialResult(
        phone: '${json['phone'] ?? ''}',
        connected: json['connected'] as bool? ?? false,
        durationSec: (json['durationSec'] as num?)?.toInt() ?? 0,
        seq: (json['seq'] as num?)?.toInt() ?? 0,
      );
}

/// 拨号进度 / 结果回传（手机 → PC）。
class DialStatus {
  const DialStatus({
    required this.taskId,
    this.batchId = '',
    this.running = false,
    this.paused = false,
    this.index = 0,
    this.total = 0,
    this.phase = '',
    this.lastPhone = '',
    this.countdown = 0,
    this.nextPhone = '',
    this.simSlot = 0,
    this.skipped = false,
    this.lastResult,
  });

  final String taskId;
  final String batchId;
  final bool running;
  final bool paused;
  final int index;
  final int total;
  final String phase;
  final String lastPhone;

  /// 距下次自动拨号的剩余秒数（倒计时阶段有效，其余为 0）。
  final int countdown;

  /// 下一个待拨号码（无则为空）。
  final String nextPhone;

  /// 本次拨号所用 SIM 卡槽（0=未知/默认，1/2=卡槽）。
  final int simSlot;

  /// 该通是否为「下一个」跳过的号码（一次性标记）。
  final bool skipped;
  final DialResult? lastResult;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'taskId': taskId,
        'batchId': batchId,
        'running': running,
        'paused': paused,
        'index': index,
        'total': total,
        'phase': phase,
        'lastPhone': lastPhone,
        'countdown': countdown,
        'nextPhone': nextPhone,
        'simSlot': simSlot,
        'skipped': skipped,
        if (lastResult != null) 'lastResult': lastResult!.toJson(),
      };

  factory DialStatus.fromJson(Map<String, dynamic> json) => DialStatus(
        taskId: '${json['taskId'] ?? ''}',
        batchId: '${json['batchId'] ?? ''}',
        running: json['running'] as bool? ?? false,
        paused: json['paused'] as bool? ?? false,
        index: (json['index'] as num?)?.toInt() ?? 0,
        total: (json['total'] as num?)?.toInt() ?? 0,
        phase: '${json['phase'] ?? ''}',
        lastPhone: '${json['lastPhone'] ?? ''}',
        countdown: (json['countdown'] as num?)?.toInt() ?? 0,
        nextPhone: '${json['nextPhone'] ?? ''}',
        simSlot: (json['simSlot'] as num?)?.toInt() ?? 0,
        skipped: json['skipped'] as bool? ?? false,
        lastResult: json['lastResult'] is Map
            ? DialResult.fromJson(
                Map<String, dynamic>.from(json['lastResult'] as Map),
              )
            : null,
      );
}

/// 手机端拨号批次摘要（PC 只读查看）。
class BatchSummary {
  const BatchSummary({
    required this.id,
    required this.name,
    this.total = 0,
    this.dialed = 0,
    this.connected = 0,
    this.customer = 0,
    this.pinned = false,
    this.createdAt,
  });

  final String id;
  final String name;
  final int total;
  final int dialed;
  final int connected;
  final int customer;
  final bool pinned;
  final DateTime? createdAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'total': total,
        'dialed': dialed,
        'connected': connected,
        'customer': customer,
        'pinned': pinned,
        if (createdAt != null) 'createdAt': createdAt!.toIso8601String(),
      };

  factory BatchSummary.fromJson(Map<String, dynamic> json) => BatchSummary(
        id: '${json['id'] ?? ''}',
        name: '${json['name'] ?? ''}',
        total: (json['total'] as num?)?.toInt() ?? 0,
        dialed: (json['dialed'] as num?)?.toInt() ?? 0,
        connected: (json['connected'] as num?)?.toInt() ?? 0,
        customer: (json['customer'] as num?)?.toInt() ?? 0,
        pinned: json['pinned'] as bool? ?? false,
        createdAt: DateTime.tryParse('${json['createdAt'] ?? ''}'),
      );
}

/// 手机端批次列表回传（手机 → PC）。
class BatchList {
  const BatchList({required this.requestId, required this.batches});

  final String requestId;
  final List<BatchSummary> batches;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'requestId': requestId,
        'batches':
            batches.map((BatchSummary b) => b.toJson()).toList(growable: false),
      };

  factory BatchList.fromJson(Map<String, dynamic> json) {
    final List<dynamic> raw = json['batches'] is List
        ? json['batches'] as List<dynamic>
        : <dynamic>[];
    return BatchList(
      requestId: '${json['requestId'] ?? ''}',
      batches: raw
          .whereType<Map<dynamic, dynamic>>()
          .map(
            (Map<dynamic, dynamic> m) =>
                BatchSummary.fromJson(Map<String, dynamic>.from(m)),
          )
          .toList(growable: false),
    );
  }
}

/// 拨号批次的同步实体。
///
/// 与 `CustomerContact` 共用同一套同步元数据（`recordId/sourceDeviceId/
/// updatedAt/version/deletedAt`），但走独立的接口通道，统计字段互不干扰。
class CallBatch {
  const CallBatch({
    required this.recordId,
    required this.name,
    this.total = 0,
    this.dialed = 0,
    this.connected = 0,
    this.customer = 0,
    this.pinned = false,
    this.createdAt,
    this.sourceDeviceId = '',
    this.updatedAt,
    this.version = 1,
    this.deletedAt,
  });

  final String recordId;
  final String name;
  final int total;
  final int dialed;
  final int connected;
  final int customer;
  final bool pinned;
  final DateTime? createdAt;
  final String sourceDeviceId;
  final DateTime? updatedAt;
  final int version;
  final DateTime? deletedAt;

  bool get deleted => deletedAt != null;

  /// 冲突判定：时间新者胜 → 相同再比版本 → 再相同视为同一版本。
  bool isNewerThan(CallBatch other) {
    final DateTime? a = updatedAt ?? createdAt;
    final DateTime? b = other.updatedAt ?? other.createdAt;
    if (a != null && b != null && a != b) return a.isAfter(b);
    if (a != null && b == null) return true;
    if (a == null && b != null) return false;
    return version > other.version;
  }

  /// 供 PC 在线设备卡片复用的只读摘要。
  BatchSummary toSummary() => BatchSummary(
        id: recordId,
        name: name,
        total: total,
        dialed: dialed,
        connected: connected,
        customer: customer,
        pinned: pinned,
        createdAt: createdAt,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'recordId': recordId,
        'name': name,
        'total': total,
        'dialed': dialed,
        'connected': connected,
        'customer': customer,
        'pinned': pinned,
        if (createdAt != null) 'createdAt': createdAt!.toIso8601String(),
        'sourceDeviceId': sourceDeviceId,
        if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
        'version': version,
        if (deletedAt != null) 'deletedAt': deletedAt!.toIso8601String(),
      };

  factory CallBatch.fromJson(Map<String, dynamic> json) => CallBatch(
        recordId: '${json['recordId'] ?? json['id'] ?? ''}'.trim(),
        name: '${json['name'] ?? ''}',
        total: (json['total'] as num?)?.toInt() ?? 0,
        dialed: (json['dialed'] as num?)?.toInt() ?? 0,
        connected: (json['connected'] as num?)?.toInt() ?? 0,
        customer: (json['customer'] as num?)?.toInt() ?? 0,
        pinned: json['pinned'] as bool? ?? false,
        createdAt: DateTime.tryParse('${json['createdAt'] ?? ''}'),
        sourceDeviceId: '${json['sourceDeviceId'] ?? ''}',
        updatedAt: DateTime.tryParse('${json['updatedAt'] ?? ''}'),
        version: (json['version'] as num?)?.toInt() ?? 1,
        deletedAt: DateTime.tryParse('${json['deletedAt'] ?? ''}'),
      );
}
