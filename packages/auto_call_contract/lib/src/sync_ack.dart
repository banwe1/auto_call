import 'customer_contact.dart';

/// 单条同步实体被拒绝的原因。
class SyncRejection {
  const SyncRejection({
    required this.entityType,
    required this.recordId,
    required this.reason,
  });

  /// 载荷不是合法的实体对象（无法解析 / 结构损坏）。
  static const String reasonInvalidPayload = 'invalid_payload';

  /// 载荷可解析但缺少主键（recordId 为空），无法按幂等键入库。
  static const String reasonMissingRecordId = 'missing_record_id';

  final String entityType;
  final String recordId;
  final String reason;

  factory SyncRejection.fromJson(Map<String, dynamic> json) => SyncRejection(
        entityType: '${json['entityType'] ?? ''}',
        recordId: '${json['recordId'] ?? ''}',
        reason: '${json['reason'] ?? ''}',
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'entityType': entityType,
        'recordId': recordId,
        'reason': reason,
      };
}

/// PC 对一次 Push 的确认结果。
///
/// 手机端只有看到自己的 recordId 出现在 [acked] 中，才能把本地
/// `sync_status` 置为已同步；没有 ACK 的记录必须保留在待同步队列。
class SyncAck {
  const SyncAck({
    required this.acked,
    this.rejected = const <SyncRejection>[],
    this.toAdopt = const <CustomerContact>[],
    this.serverTime,
    this.inserted = 0,
    this.updated = 0,
    this.unchanged = 0,
  });

  final Map<String, List<String>> acked;
  final List<SyncRejection> rejected;

  /// PC 端版本更新、需要手机先写回本地的记录。
  final List<CustomerContact> toAdopt;

  /// PC 处理完成后的服务器时间；后续 Pull 的 since 基准。
  final DateTime? serverTime;

  final int inserted;
  final int updated;
  final int unchanged;

  bool isAcked(String entityType, String recordId) =>
      acked[entityType]?.contains(recordId) ?? false;

  int get ackedCount => acked.values
      .fold<int>(0, (int sum, List<String> ids) => sum + ids.length);

  factory SyncAck.fromJson(Map<String, dynamic> json) {
    final Map<String, List<String>> acked = <String, List<String>>{};
    final Object? rawAcked = json['acked'];
    if (rawAcked is Map) {
      for (final MapEntry<dynamic, dynamic> entry in rawAcked.entries) {
        final Object? value = entry.value;
        if (value is! List) continue;
        acked[entry.key.toString()] = value
            .map((dynamic item) => '${item ?? ''}'.trim())
            .where((String item) => item.isNotEmpty)
            .toList(growable: false);
      }
    }
    final Object? rawRejected = json['rejected'];
    final List<SyncRejection> rejected = rawRejected is List
        ? rawRejected
            .whereType<Map<dynamic, dynamic>>()
            .map(
              (Map<dynamic, dynamic> item) => SyncRejection.fromJson(
                item.map(
                  (dynamic key, dynamic value) =>
                      MapEntry<String, dynamic>(key.toString(), value),
                ),
              ),
            )
            .toList(growable: false)
        : const <SyncRejection>[];

    final Object? rawAdopt = json['toAdopt'];
    final List<CustomerContact> toAdopt = rawAdopt is List
        ? rawAdopt
            .whereType<Map<dynamic, dynamic>>()
            .map(
              (Map<dynamic, dynamic> item) => CustomerContact.fromJson(
                item.map(
                  (dynamic key, dynamic value) =>
                      MapEntry<String, dynamic>(key.toString(), value),
                ),
              ),
            )
            .toList(growable: false)
        : const <CustomerContact>[];

    final Object? rawStats = json['stats'];
    final Map<String, dynamic> stats = rawStats is Map
        ? rawStats.map(
            (dynamic key, dynamic value) =>
                MapEntry<String, dynamic>(key.toString(), value),
          )
        : const <String, dynamic>{};

    return SyncAck(
      acked: acked,
      rejected: rejected,
      toAdopt: toAdopt,
      serverTime: DateTime.tryParse('${json['serverTime'] ?? ''}'),
      inserted: (stats['inserted'] as num?)?.toInt() ?? 0,
      updated: (stats['updated'] as num?)?.toInt() ?? 0,
      unchanged: (stats['unchanged'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'protocol': 2,
        'serverTime': (serverTime ?? DateTime.now().toUtc()).toIso8601String(),
        'acked': acked,
        'rejected':
            rejected.map((SyncRejection item) => item.toJson()).toList(),
        'toAdopt': toAdopt
            .map((CustomerContact item) => item.toJson())
            .toList(growable: false),
        'stats': <String, dynamic>{
          'inserted': inserted,
          'updated': updated,
          'unchanged': unchanged,
        },
      };
}
