import '../viewmodels/Customer.dart';
import 'CustomerSyncService.dart';
import 'NumberMeta.dart';
import 'PcHubClient.dart';

/// 一次双向同步的统计结果。
class PcHubSyncOutcome {
  const PcHubSyncOutcome({
    required this.pulled,
    required this.pushed,
    required this.remoteNewer,
    required this.localNewer,
  });

  /// 写回手机端的条数（远端更新 + 推送后回填）。
  final int pulled;

  /// 推送给 PC Hub 的条数。
  final int pushed;

  final int remoteNewer;
  final int localNewer;

  bool get unchanged => pulled == 0 && pushed == 0;
}

/// 手机端与 PC Hub 的同步编排：
/// 拉取增量 → 按 UID 合并 → 写回本地 → 推送本地较新记录 → 回填 PC 较新记录。
class PcHubSyncService {
  PcHubSyncService({
    required this.gateway,
    required this.loadAll,
    required this.saveAll,
  });

  final PcHubGateway gateway;
  final Future<List<Customer>> Function() loadAll;
  final Future<void> Function(List<Customer>) saveAll;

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

    int pushed = 0;
    if (merged.toPush.isNotEmpty) {
      final PcHubPushResult result = await gateway.push(merged.toPush);
      pushed = merged.toPush.length;
      if (result.adopt.isNotEmpty) {
        final List<Customer> adopt = result.adopt
            .map((CustomerSyncRecord record) => record.toCustomer())
            .toList(growable: false);
        await saveAll(adopt);
        pulled += adopt.length;
      }
    }

    return PcHubSyncOutcome(
      pulled: pulled,
      pushed: pushed,
      remoteNewer: merged.remoteNewer,
      localNewer: merged.localNewer,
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
