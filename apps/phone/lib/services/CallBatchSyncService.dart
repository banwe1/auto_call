import 'package:auto_call_contract/auto_call_contract.dart';

import 'BatchService.dart';

/// 拨号批次 ↔ 同步实体的转换与增量筛选。
///
/// 批次走独立通道（`/api/sync/batches/*`），与客户载荷互不混用，统计字段
/// 不会因为客户同步被覆盖。
class CallBatchSyncService {
  CallBatchSyncService._();

  /// 本地批次 → 同步实体。
  static CallBatch toRecord(DialBatch batch) => CallBatch(
        recordId: batch.id,
        name: batch.name,
        total: batch.total,
        dialed: batch.dialed,
        connected: batch.connected,
        customer: batch.customer,
        pinned: batch.pinned,
        createdAt: batch.createdAt,
        sourceDeviceId: batch.sourceDeviceId,
        updatedAt: batch.updatedAt,
        version: batch.version,
        deletedAt: batch.deletedAt,
      );

  /// 同步实体 → 本地批次（保留墓碑，交由 `BatchService.mergeRemote` 决定是否覆盖）。
  static DialBatch fromRecord(CallBatch record) => DialBatch(
        id: record.recordId,
        name: record.name,
        createdAt: record.createdAt ?? DateTime.now(),
        total: record.total,
        dialed: record.dialed,
        connected: record.connected,
        customer: record.customer,
        pinned: record.pinned,
        sourceDeviceId: record.sourceDeviceId,
        updatedAt: record.updatedAt ?? record.createdAt,
        version: record.version,
        deletedAt: record.deletedAt,
      );

  /// 筛出需要推送的批次：`since` 为空时全量，否则只取之后修改过的。
  static List<CallBatch> dirty(
    Iterable<DialBatch> batches, {
    DateTime? since,
  }) {
    return batches
        .where((DialBatch batch) {
          if (since == null) return true;
          return batch.updatedAt.isAfter(since);
        })
        .map(toRecord)
        .toList(growable: false);
  }
}
