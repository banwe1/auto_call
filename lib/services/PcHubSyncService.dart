import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:flutter/foundation.dart';

import '../viewmodels/Customer.dart';
import 'BatchService.dart';
import 'CallBatchSyncService.dart';
import 'CallLogSyncService.dart';
import 'CustomerSyncService.dart';
import 'NumberMeta.dart';
import 'PcHubClient.dart';
import 'PcHubOutbox.dart';

/// 一次双向同步的统计结果。
class PcHubSyncOutcome {
  const PcHubSyncOutcome({
    required this.pulled,
    required this.pushed,
    required this.remoteNewer,
    required this.localNewer,
    this.batchesPushed = 0,
    this.batchesPulled = 0,
    this.callsPushed = 0,
    this.callsPulled = 0,
  });

  /// 写回手机端的条数（远端更新 + 推送后回填）。
  final int pulled;

  /// 推送给 PC Hub 的联系人条数（手机端不再推送联系人，恒为 0）。
  final int pushed;

  final int remoteNewer;
  final int localNewer;

  /// 拨号批次推送 / 拉取条数（独立通道）。
  final int batchesPushed;
  final int batchesPulled;

  /// 通话记录推送 / 拉取条数（独立通道）。
  final int callsPushed;
  final int callsPulled;

  bool get unchanged =>
      pulled == 0 &&
      pushed == 0 &&
      batchesPushed == 0 &&
      batchesPulled == 0 &&
      callsPushed == 0 &&
      callsPulled == 0;
}

/// 手机端与 PC Hub 的同步编排：
/// 拉取增量 → 按 UID 合并 → 写回本地；联系人只拉不推（PC 为唯一写者），
/// 通话记录与拨号批次走各自独立通道上行。
class PcHubSyncService {
  PcHubSyncService({
    required this.gateway,
    required this.loadAll,
    required this.saveAll,
    this.outbox,
    this.batchGateway,
    this.loadBatches,
    this.mergeBatches,
    this.callLogGateway,
    this.loadCallLogs,
    this.mergeCallLogs,
  });

  final PcHubGateway gateway;
  final Future<List<Customer>> Function() loadAll;
  final Future<void> Function(List<Customer>) saveAll;

  /// 联系人推送队列（已停用：手机端不再推送联系人，保留以兼容旧调用）。
  final PcHubOutbox? outbox;

  /// 拨号批次独立通道；三者都不为空时才执行批次同步。
  final PcHubBatchGateway? batchGateway;
  final Future<List<DialBatch>> Function()? loadBatches;
  final Future<void> Function(List<DialBatch>)? mergeBatches;

  /// 通话记录独立通道；通道与加载器都不为空时才执行通话同步。
  final PcHubCallLogGateway? callLogGateway;
  final Future<List<CallLog>> Function()? loadCallLogs;
  final Future<void> Function(List<CallLog>)? mergeCallLogs;

  Future<PcHubSyncOutcome> sync({DateTime? since}) async {
    final List<Customer> local = await _loadWithSyncMeta();
    final PcHubChanges changes = await gateway.fetchChanges(since: since);
    final SyncMergeResult merged = CustomerSyncService.mergeLocalWithRemote(
      local,
      remote: changes.records,
    );

    int pulled = merged.toSave.length;
    if (merged.toSave.isNotEmpty) {
      await saveAll(merged.toSave);
    }

    // 手机端不修改联系人：本地变更不回传 PC（PC 为唯一写者）。
    // 仅拉取 PC 数据；通话记录 / 批次走各自独立通道上行。
    const int pushed = 0;

    final _BatchSyncStats batchStats = await _syncBatches(since);
    final _CallSyncStats callStats = await _syncCalls(since);

    return PcHubSyncOutcome(
      pulled: pulled,
      pushed: pushed,
      remoteNewer: merged.remoteNewer,
      localNewer: merged.localNewer,
      batchesPushed: batchStats.pushed,
      batchesPulled: batchStats.pulled,
      callsPushed: callStats.pushed,
      callsPulled: callStats.pulled,
    );
  }

  /// 批次独立通道：推送本地增量 → 拉取远端增量并合并。任何一步失败都会
  /// 抛出，由上层按“本次同步失败”处理，不影响已完成的客户同步。
  Future<_BatchSyncStats> _syncBatches(DateTime? since) async {
    final PcHubBatchGateway? gateway = batchGateway;
    final Future<List<DialBatch>> Function()? loader = loadBatches;
    if (gateway == null || loader == null) {
      return const _BatchSyncStats(pushed: 0, pulled: 0);
    }

    int pushed = 0;
    final List<CallBatch> dirty = CallBatchSyncService.dirty(
      await loader(),
      since: since,
    );
    if (dirty.isNotEmpty) {
      final PcHubBatchPushResult result = await gateway.pushBatches(dirty);
      // PC 明确 ACK 的才算推送成功；旧版 PC 不回 acked 时退回“提交条数”。
      pushed = result.ackedIds.isEmpty ? dirty.length : result.ackedIds.length;
      _logRejected('拨号批次', result.rejected);
      final Future<void> Function(List<DialBatch>)? merge = mergeBatches;
      if (result.adopt.isNotEmpty && merge != null) {
        await merge(
          result.adopt
              .map(CallBatchSyncService.fromRecord)
              .toList(growable: false),
        );
      }
    }

    int pulled = 0;
    final PcHubBatchChanges changes = await gateway.fetchBatchChanges(
      since: since,
    );
    if (changes.batches.isNotEmpty) {
      final List<DialBatch> incoming = changes.batches
          .map(CallBatchSyncService.fromRecord)
          .toList(growable: false);
      pulled = incoming.length;
      await mergeBatches?.call(incoming);
    }
    return _BatchSyncStats(pushed: pushed, pulled: pulled);
  }

  /// 通话记录独立通道（事件型）：推送本地增量 → 拉取远端增量并合并。
  ///
  /// 事件不可覆盖，合并只做并集与去重；拉取后把完整视图写回缓存，避免
  /// "拉下来就丢"。任何一步失败都会抛出，由上层按"本次同步失败"处理。
  Future<_CallSyncStats> _syncCalls(DateTime? since) async {
    final PcHubCallLogGateway? gateway = callLogGateway;
    final Future<List<CallLog>> Function()? loader = loadCallLogs;
    if (gateway == null || loader == null) {
      return const _CallSyncStats(pushed: 0, pulled: 0);
    }

    final List<CallLog> local = await loader();
    int pushed = 0;
    final List<CallLog> outgoing =
        CallLogSyncService.dirty(local, since: since);
    if (outgoing.isNotEmpty) {
      final PcHubCallLogPushResult result =
          await gateway.pushCallLogs(outgoing);
      pushed =
          result.ackedIds.isEmpty ? outgoing.length : result.ackedIds.length;
      _logRejected('通话记录', result.rejected);
    }

    int pulled = 0;
    final PcHubCallLogChanges changes = await gateway.fetchCallLogChanges(
      since: since,
    );
    if (changes.calls.isNotEmpty) {
      pulled = changes.calls.length;
      final List<CallLog> mergedLogs =
          CallLogSyncService.mergeEvents(local, changes.calls);
      await mergeCallLogs?.call(mergedLogs);
    }
    return _CallSyncStats(pushed: pushed, pulled: pulled);
  }

  /// 推送一组记录并按 ACK 出队，同时把 PC 较新记录写回本地。
  ///
  /// 返回回填本地的条数。只有 PC 明确 ACK 的记录才离开待推送队列。
  static Future<int> pushWithAck({
    required PcHubGateway gateway,
    required List<CustomerSyncRecord> records,
    required Future<void> Function(List<Customer>) saveAll,
    PcHubOutbox? outbox,
  }) async {
    if (records.isEmpty) return 0;
    final List<String> uids = records
        .map((CustomerSyncRecord record) => record.uid)
        .toList(growable: false);
    // 先登记再推：中途失败时 UID 留在队列里，下次同步继续补推。
    await outbox?.add(uids);
    final PcHubPushResult result = await gateway.push(records);
    // 只有 PC 明确 ACK 的记录才出队；未确认的留在队列等下次重试。
    // 旧版 PC 不返回 acked 时，回退为“落库条数大于 0 视为全部确认”。
    final Set<String> acked = result.ackedUids.isNotEmpty
        ? result.ackedUids
        : (result.savedCount > 0 ? uids.toSet() : const <String>{});
    // 被拒（rejected）的条目也必须出队：PC 已明确不再接收，留在队列只会无限重推。
    final Set<String> rejectedIds = result.rejected
        .map((SyncRejection item) => item.recordId.trim())
        .where((String id) => id.isNotEmpty)
        .toSet();
    final List<String> confirmed = uids
        .where(
          (String uid) => acked.contains(uid) || rejectedIds.contains(uid),
        )
        .toList(growable: false);
    if (confirmed.isNotEmpty) await outbox?.removeAll(confirmed);
    _logRejected('联系人', result.rejected);
    if (result.adopt.isEmpty) return 0;
    final List<Customer> adopt = result.adopt
        .map((CustomerSyncRecord record) => record.toCustomer())
        .toList(growable: false);
    await saveAll(adopt);
    return adopt.length;
  }

  /// 记录一次推送中被 PC 拒收的条目；只输出条数与原因集合，不打印载荷。
  static void _logRejected(String channel, List<SyncRejection> rejected) {
    if (rejected.isEmpty) return;
    final String reasons =
        rejected.map((SyncRejection item) => item.reason).toSet().join('、');
    debugPrint(
      'PcHub $channel 推送：${rejected.length} 条被拒（$reasons），已出队/跳过',
    );
  }

  /// 加载全部客户（含软删除，tombstone 也要参与合并），
  /// 并补齐 UID/版本元数据后落库，保证同步锚点稳定。
  Future<List<Customer>> _loadWithSyncMeta() async {
    final List<Customer> all = await loadAll();
    final List<Customer> changed = <Customer>[];
    for (final Customer customer in all) {
      if (NumberMeta.ensureSyncMeta(customer)) changed.add(customer);
    }
    if (changed.isNotEmpty) await saveAll(changed);
    return all;
  }
}

class _BatchSyncStats {
  const _BatchSyncStats({required this.pushed, required this.pulled});

  final int pushed;
  final int pulled;
}

class _CallSyncStats {
  const _CallSyncStats({required this.pushed, required this.pulled});

  final int pushed;
  final int pulled;
}
