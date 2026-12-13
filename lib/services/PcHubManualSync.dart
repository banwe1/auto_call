import 'package:auto_call_contract/auto_call_contract.dart';

import '../viewmodels/Customer.dart';
import 'BatchService.dart';
import 'CallBatchSyncService.dart';
import 'CallLogSyncService.dart';
import 'CustomerSyncService.dart';
import 'NumberMeta.dart';
import 'PcHubClient.dart';
import 'PcHubSyncService.dart';

/// 一次手动上传 / 拉取的结果。
class PcHubManualSyncResult {
  const PcHubManualSyncResult({
    required this.pushed,
    required this.pulled,
    this.batchesPushed = 0,
    this.batchesPulled = 0,
    this.callsPushed = 0,
    this.callsPulled = 0,
  });

  final int pushed;
  final int pulled;

  /// 拨号批次（独立通道）推送 / 拉取条数。
  final int batchesPushed;
  final int batchesPulled;

  /// 通话记录（独立通道）推送 / 拉取条数。
  final int callsPushed;
  final int callsPulled;
}

/// 手机端「上传数据 / 获取最新汇总」两个手动按钮的编排。
///
/// 与自动同步解耦：只触发单次 Push 或 Pull，不改动自动同步配置。
class PcHubManualSync {
  PcHubManualSync({
    required Future<PcHubGateway?> Function() clientBuilder,
    required Future<List<Customer>> Function() loadAll,
    required Future<void> Function(List<Customer>) saveAll,
    Future<DateTime?> Function()? lastSyncedAt,
    Future<void> Function()? onChanged,
    Future<List<DialBatch>> Function()? loadBatches,
    Future<void> Function(List<DialBatch>)? mergeBatches,
    Future<List<CallLog>> Function()? loadCallLogs,
    Future<void> Function(List<CallLog>)? mergeCallLogs,
  })  : _clientBuilder = clientBuilder,
        _loadAll = loadAll,
        _saveAll = saveAll,
        _lastSyncedAt = lastSyncedAt,
        _onChanged = onChanged,
        _loadBatches = loadBatches,
        _mergeBatches = mergeBatches,
        _loadCallLogs = loadCallLogs,
        _mergeCallLogs = mergeCallLogs;

  final Future<PcHubGateway?> Function() _clientBuilder;
  final Future<List<Customer>> Function() _loadAll;
  final Future<void> Function(List<Customer>) _saveAll;
  final Future<DateTime?> Function()? _lastSyncedAt;
  final Future<void> Function()? _onChanged;
  final Future<List<DialBatch>> Function()? _loadBatches;
  final Future<void> Function(List<DialBatch>)? _mergeBatches;
  final Future<List<CallLog>> Function()? _loadCallLogs;
  final Future<void> Function(List<CallLog>)? _mergeCallLogs;

  /// 待上传条数：更新时间晚于上次同步时间的本地记录（客户 + 批次 + 通话）。
  Future<int> pendingUploadCount() async {
    final DateTime? since = await _lastSyncedAt?.call();
    final List<Customer> all = await _loadAll();
    int count = 0;
    for (final Customer customer in all) {
      final DateTime? updatedAt = NumberMeta.updatedAtOf(customer);
      // 无时间戳的旧数据无法判断，保守计入待上传。
      if (since == null || updatedAt == null || updatedAt.isAfter(since)) {
        count++;
      }
    }
    final List<DialBatch>? batches = await _loadBatches?.call();
    if (batches != null) {
      count += CallBatchSyncService.dirty(batches, since: since).length;
    }
    final List<CallLog>? calls = await _loadCallLogs?.call();
    if (calls != null) {
      count += CallLogSyncService.dirty(calls, since: since).length;
    }
    return count;
  }

  /// 上传：把本地较新记录推给 PC，按 ACK 出队并回填 PC 较新记录。
  Future<PcHubManualSyncResult> upload() async {
    final PcHubGateway? gateway = await _clientBuilder();
    if (gateway == null) {
      throw const PcHubException('尚未配对，请先完成配对');
    }
    final DateTime? since = await _lastSyncedAt?.call();
    final List<Customer> all = await _loadAll();
    final List<CustomerSyncRecord> records = <CustomerSyncRecord>[];
    for (final Customer customer in all) {
      final DateTime? updatedAt = NumberMeta.updatedAtOf(customer);
      if (since == null || updatedAt == null || updatedAt.isAfter(since)) {
        records.add(CustomerSyncRecord.fromCustomer(customer));
      }
    }
    final int pulled = await PcHubSyncService.pushWithAck(
      gateway: gateway,
      records: records,
      saveAll: _saveAll,
    );
    final int batchesPushed = await _pushBatches(gateway, since);
    final int callsPushed = await _pushCalls(gateway, since);
    await _onChanged?.call();
    return PcHubManualSyncResult(
      pushed: records.length,
      pulled: pulled,
      batchesPushed: batchesPushed,
      callsPushed: callsPushed,
    );
  }

  /// 拉取：按上次同步时间取增量，写回本地较新记录。
  Future<PcHubManualSyncResult> pull() async {
    final PcHubGateway? gateway = await _clientBuilder();
    if (gateway == null) {
      throw const PcHubException('尚未配对，请先完成配对');
    }
    final DateTime? since = await _lastSyncedAt?.call();
    final List<Customer> all = await _loadAll();
    final PcHubChanges changes = await gateway.fetchChanges(since: since);
    int pulled = 0;
    if (changes.records.isNotEmpty) {
      final SyncMergeResult merged = CustomerSyncService.mergeLocalWithRemote(
        all,
        remote: changes.records,
      );
      if (merged.toSave.isNotEmpty) {
        await _saveAll(merged.toSave);
      }
      pulled = merged.toSave.length;
    }
    final int batchesPulled = await _pullBatches(gateway, since);
    final int callsPulled = await _pullCalls(gateway, since);
    await _onChanged?.call();
    return PcHubManualSyncResult(
      pushed: 0,
      pulled: pulled,
      batchesPulled: batchesPulled,
      callsPulled: callsPulled,
    );
  }

  Future<int> _pushBatches(PcHubGateway gateway, DateTime? since) async {
    final Future<List<DialBatch>> Function()? loader = _loadBatches;
    if (loader == null || gateway is! PcHubBatchGateway) return 0;
    final PcHubBatchGateway batchGateway = gateway as PcHubBatchGateway;
    final List<CallBatch> dirty = CallBatchSyncService.dirty(
      await loader(),
      since: since,
    );
    if (dirty.isEmpty) return 0;
    final PcHubBatchPushResult result = await batchGateway.pushBatches(dirty);
    if (result.adopt.isNotEmpty) {
      await _mergeBatches?.call(
        result.adopt.map(CallBatchSyncService.fromRecord).toList(
              growable: false,
            ),
      );
    }
    return dirty.length;
  }

  Future<int> _pullBatches(PcHubGateway gateway, DateTime? since) async {
    final Future<void> Function(List<DialBatch>)? merge = _mergeBatches;
    if (merge == null || gateway is! PcHubBatchGateway) return 0;
    final PcHubBatchGateway batchGateway = gateway as PcHubBatchGateway;
    final PcHubBatchChanges changes = await batchGateway.fetchBatchChanges(
      since: since,
    );
    if (changes.batches.isEmpty) return 0;
    final List<DialBatch> incoming = changes.batches
        .map(CallBatchSyncService.fromRecord)
        .toList(growable: false);
    await merge(incoming);
    return incoming.length;
  }

  Future<int> _pushCalls(PcHubGateway gateway, DateTime? since) async {
    final Future<List<CallLog>> Function()? loader = _loadCallLogs;
    if (loader == null || gateway is! PcHubCallLogGateway) return 0;
    final PcHubCallLogGateway callGateway = gateway as PcHubCallLogGateway;
    final List<CallLog> outgoing = CallLogSyncService.dirty(
      await loader(),
      since: since,
    );
    if (outgoing.isEmpty) return 0;
    await callGateway.pushCallLogs(outgoing);
    return outgoing.length;
  }

  Future<int> _pullCalls(PcHubGateway gateway, DateTime? since) async {
    final Future<void> Function(List<CallLog>)? merge = _mergeCallLogs;
    final Future<List<CallLog>> Function()? loader = _loadCallLogs;
    if (merge == null || loader == null || gateway is! PcHubCallLogGateway) {
      return 0;
    }
    final PcHubCallLogGateway callGateway = gateway as PcHubCallLogGateway;
    final PcHubCallLogChanges changes = await callGateway.fetchCallLogChanges(
      since: since,
    );
    if (changes.calls.isEmpty) return 0;
    final List<CallLog> merged = CallLogSyncService.mergeEvents(
      await loader(),
      changes.calls,
    );
    await merge(merged);
    return changes.calls.length;
  }
}
