import 'package:auto_call_contract/auto_call_contract.dart';

import 'DialHistoryStore.dart';

/// 拨号记录 ↔ 通话事实实体的转换与事件合并。
///
/// 通话记录是"事件型"数据：只追加、不覆盖。这里不比较版本或时间先后，
/// 只做并集与去重，保证两端的真实记录都被保留。
class CallLogSyncService {
  CallLogSyncService._();

  /// 确定性 recordId：号码 + 拨号时刻（毫秒）+ 拨号秒。
  ///
  /// 同一通电话在任何一端都能算出同一个 id，因此重复上报天然幂等；
  /// 也无需依赖原生侧生成 UUID（原生拨号历史目前只读）。
  static String recordIdFor({
    required String number,
    required DateTime dialedAt,
    required int dialSeconds,
  }) =>
      'call-$number-${dialedAt.toUtc().millisecondsSinceEpoch}-$dialSeconds';

  /// 本地拨号记录 → 同步实体（手机是事实源，标记 `origin=phone`）。
  static CallLog toRecord(DialRecord record) => CallLog(
        recordId: recordIdFor(
          number: record.number,
          dialedAt: record.at,
          dialSeconds: record.dialSec,
        ),
        number: record.number,
        dialedAt: record.at,
        connected: record.connected,
        durationSec: record.talkSec,
        dialSeconds: record.dialSec,
        timeLabel: record.timeLabel,
        batchId: record.batchId,
        batchName: record.batchName,
        source: record.source,
        origin: 'phone',
        createdAt: record.at,
      );

  /// 同步实体 → 本地拨号记录（供手机查询页合并展示）。
  static DialRecord fromRecord(CallLog log) => DialRecord(
        number: log.number,
        connected: log.connected,
        talkSec: log.durationSec,
        dialSec: log.dialSeconds,
        at: log.dialedAt ?? DateTime.fromMillisecondsSinceEpoch(0),
        timeLabel: log.timeLabel.isNotEmpty
            ? log.timeLabel
            : formatTimeLabel(log.dialedAt),
        batchId: log.batchId,
        batchName: log.batchName,
        source: log.source,
      );

  /// 拨号记录展示用的时间标签，与原生 `yyyy/MM/dd HH:mm:ss` 保持一致。
  static String formatTimeLabel(DateTime? at) {
    if (at == null) return '';
    final DateTime local = at.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${local.year}/${two(local.month)}/${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  }

  /// 需要推送的通话：`since` 为空时全量，否则只取之后发生的（含作废标记）。
  static List<CallLog> dirty(
    Iterable<CallLog> calls, {
    DateTime? since,
  }) {
    return calls.where((CallLog call) {
      if (since == null) return true;
      final DateTime? at = call.dialedAt;
      return at == null || at.isAfter(since);
    }).toList(growable: false);
  }

  /// 事件合并：按 recordId 取并集，同 id 只补作废标记，事实字段不覆盖。
  ///
  /// [local] 优先（手机是事实源）；[remote] 仅补充本地没有的记录。跨来源
  /// 指纹命中时并入已有记录，避免同一通电话存两份。
  static List<CallLog> mergeEvents(
    Iterable<CallLog> local,
    Iterable<CallLog> remote,
  ) {
    final Map<String, CallLog> byId = <String, CallLog>{};
    for (final CallLog call in local) {
      if (call.recordId.isEmpty) continue;
      byId.putIfAbsent(call.recordId, () => call);
    }
    for (final CallLog call in remote) {
      if (call.recordId.isEmpty) continue;
      final CallLog? existing = byId[call.recordId];
      if (existing != null) {
        if (existing.voidedAt == null && call.voidedAt != null) {
          byId[call.recordId] = _withVoided(existing, call.voidedAt!);
        }
        continue;
      }
      final CallLog? twin = _findTwin(byId.values, call);
      if (twin == null) {
        byId[call.recordId] = call;
      } else if (twin.voidedAt == null && call.voidedAt != null) {
        byId[twin.recordId] = _withVoided(twin, call.voidedAt!);
      }
    }
    return byId.values.toList(growable: false);
  }

  static CallLog? _findTwin(Iterable<CallLog> existing, CallLog candidate) {
    for (final CallLog call in existing) {
      if (call.sameCallAs(candidate)) return call;
    }
    return null;
  }

  static CallLog _withVoided(CallLog base, DateTime voidedAt) => CallLog(
        recordId: base.recordId,
        number: base.number,
        dialedAt: base.dialedAt,
        connected: base.connected,
        durationSec: base.durationSec,
        dialSeconds: base.dialSeconds,
        timeLabel: base.timeLabel,
        batchId: base.batchId,
        batchName: base.batchName,
        source: base.source,
        origin: base.origin,
        createdAt: base.createdAt,
        voidedAt: voidedAt,
      );
}
