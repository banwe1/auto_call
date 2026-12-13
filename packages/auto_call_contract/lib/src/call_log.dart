/// 一条通话记录（事件型事实数据）。
///
/// 与"状态型"实体（如客户资料、批次统计）不同：通话记录是"发生过的事"，
/// 只追加、不覆盖。两端都可能产生，合并时按 `recordId` 取并集，同一通只去重
/// 不判输赢；事实字段（时间 / 时长 / 是否接通）一律不被另一端覆盖。需要
/// "作废"时写 [voidedAt] 标记，而不是物理删除另一端的原始记录。
class CallLog {
  const CallLog({
    required this.recordId,
    required this.number,
    required this.dialedAt,
    this.connected = false,
    this.durationSec = 0,
    this.dialSeconds = 0,
    this.timeLabel = '',
    this.batchId = '',
    this.batchName = '',
    this.source = 'auto',
    this.origin = 'phone',
    this.createdAt,
    this.voidedAt,
  });

  /// 全局唯一键。手机端用确定性指纹（号码 + 拨号时刻 + 拨号秒）生成，
  /// 保证同一通电话在多端得到同一个 key，从而天然幂等、无需胜负判定。
  final String recordId;
  final String number;
  final DateTime? dialedAt;
  final bool connected;

  /// 通话时长（秒）。
  final int durationSec;

  /// 拨号耗时（秒），即响铃到接通/挂断的时间。
  final int dialSeconds;
  final String timeLabel;
  final String batchId;
  final String batchName;

  /// auto（自动连拨）/ manual（手动拨号）。
  final String source;

  /// phone（手机上报的真实记录）/ pc（电脑补录）。
  final String origin;
  final DateTime? createdAt;

  /// 作废标记：非空表示该事实被标注作废，但不删除原始数据。
  final DateTime? voidedAt;

  bool get voided => voidedAt != null;

  /// 判定两条记录是否指向同一通电话（跨来源兜底去重）。
  ///
  /// 仅当来源不同（手机 vs 电脑）、号码一致、拨号时刻相差不超过
  /// [tolerance] 时才视为同一通，避免把手机内同号码连续拨出的两通真实电话
  /// 误合并。相同来源的两条永远视为两通独立电话。
  bool sameCallAs(
    CallLog other, {
    Duration tolerance = const Duration(seconds: 60),
  }) {
    if (origin == other.origin) return false;
    if (number != other.number) return false;
    final DateTime? a = dialedAt;
    final DateTime? b = other.dialedAt;
    if (a == null || b == null) return false;
    return a.difference(b).abs() <= tolerance;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'recordId': recordId,
        'number': number,
        if (dialedAt != null) 'dialedAt': dialedAt!.toUtc().toIso8601String(),
        'connected': connected,
        'durationSec': durationSec,
        'dialSeconds': dialSeconds,
        'timeLabel': timeLabel,
        'batchId': batchId,
        'batchName': batchName,
        'source': source,
        'origin': origin,
        if (createdAt != null)
          'createdAt': createdAt!.toUtc().toIso8601String(),
        if (voidedAt != null) 'voidedAt': voidedAt!.toUtc().toIso8601String(),
      };

  factory CallLog.fromJson(Map<String, dynamic> json) => CallLog(
        recordId: '${json['recordId'] ?? json['id'] ?? ''}'.trim(),
        number: '${json['number'] ?? ''}'.trim(),
        dialedAt: DateTime.tryParse('${json['dialedAt'] ?? json['at'] ?? ''}'),
        connected: json['connected'] as bool? ?? false,
        durationSec: (json['durationSec'] as num?)?.toInt() ?? 0,
        dialSeconds: (json['dialSeconds'] as num?)?.toInt() ?? 0,
        timeLabel: '${json['timeLabel'] ?? ''}',
        batchId: '${json['batchId'] ?? ''}',
        batchName: '${json['batchName'] ?? ''}',
        source: '${json['source'] ?? 'auto'}',
        origin: '${json['origin'] ?? 'phone'}',
        createdAt: DateTime.tryParse('${json['createdAt'] ?? ''}'),
        voidedAt: DateTime.tryParse('${json['voidedAt'] ?? ''}'),
      );
}
