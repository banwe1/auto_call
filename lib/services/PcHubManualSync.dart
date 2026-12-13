import '../viewmodels/Customer.dart';
import 'CustomerSyncService.dart';
import 'NumberMeta.dart';
import 'PcHubClient.dart';
import 'PcHubSyncService.dart';

/// 一次手动上传 / 拉取的结果。
class PcHubManualSyncResult {
  const PcHubManualSyncResult({
    required this.pushed,
    required this.pulled,
  });

  final int pushed;
  final int pulled;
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
  })  : _clientBuilder = clientBuilder,
        _loadAll = loadAll,
        _saveAll = saveAll,
        _lastSyncedAt = lastSyncedAt,
        _onChanged = onChanged;

  final Future<PcHubGateway?> Function() _clientBuilder;
  final Future<List<Customer>> Function() _loadAll;
  final Future<void> Function(List<Customer>) _saveAll;
  final Future<DateTime?> Function()? _lastSyncedAt;
  final Future<void> Function()? _onChanged;

  /// 待上传条数：更新时间晚于上次同步时间的本地记录。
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
    await _onChanged?.call();
    return PcHubManualSyncResult(pushed: records.length, pulled: pulled);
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
    if (changes.records.isEmpty) {
      return const PcHubManualSyncResult(pushed: 0, pulled: 0);
    }
    final SyncMergeResult merged = CustomerSyncService.mergeLocalWithRemote(
      all,
      remote: changes.records,
    );
    if (merged.toSave.isNotEmpty) {
      await _saveAll(merged.toSave);
    }
    await _onChanged?.call();
    return PcHubManualSyncResult(pushed: 0, pulled: merged.toSave.length);
  }
}
