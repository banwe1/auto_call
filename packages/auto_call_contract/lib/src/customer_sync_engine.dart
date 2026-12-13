import 'customer_contact.dart';

/// 一次合并的结果。
class CustomerMergeResult {
  const CustomerMergeResult({
    required this.toSave,
    required this.toPush,
    required this.remoteNewer,
    required this.localNewer,
  });

  /// 需要写回手机端的远端新数据。
  final List<CustomerContact> toSave;

  /// 需要推送给 PC Hub 的本地数据。
  final List<CustomerContact> toPush;

  final int remoteNewer;
  final int localNewer;
}

/// 以 UID 为锚点、按 `updatedAt -> version -> PC Hub wins` 合并的纯逻辑引擎。
class CustomerSyncEngine {
  CustomerSyncEngine._();

  static CustomerMergeResult merge({
    required List<CustomerContact> local,
    required List<CustomerContact> remote,
  }) {
    final List<CustomerContact> toSave = <CustomerContact>[];
    final List<CustomerContact> toPush = <CustomerContact>[];
    int remoteNewer = 0;
    int localNewer = 0;

    final Map<String, CustomerContact> localByUid = <String, CustomerContact>{};
    for (final CustomerContact contact in _dedupeLatest(local)) {
      if (contact.uid.isEmpty) continue;
      localByUid[contact.uid] = contact;
    }

    final Map<String, CustomerContact> remoteByUid =
        <String, CustomerContact>{};
    for (final CustomerContact contact in _dedupeLatest(remote)) {
      if (contact.uid.isEmpty) continue;
      remoteByUid[contact.uid] = contact;
    }

    for (final CustomerContact remoteContact in remoteByUid.values) {
      final CustomerContact? localContact =
          localByUid.remove(remoteContact.uid);
      if (localContact == null) {
        toSave.add(remoteContact);
        remoteNewer++;
        continue;
      }

      if (_remoteWins(remoteContact, localContact)) {
        toSave.add(remoteContact);
        remoteNewer++;
      } else if (_localWins(remoteContact, localContact)) {
        toPush.add(localContact);
        localNewer++;
      }
      // 完全相等：PC Hub 为准，不推送本地。
    }

    for (final CustomerContact leftover in localByUid.values) {
      toPush.add(leftover);
      localNewer++;
    }

    return CustomerMergeResult(
      toSave: toSave,
      toPush: toPush,
      remoteNewer: remoteNewer,
      localNewer: localNewer,
    );
  }

  /// 同一批次内重复的 recordId 先取更新时间最新的一条，避免输入顺序决定结果。
  static List<CustomerContact> _dedupeLatest(Iterable<CustomerContact> items) {
    final Map<String, CustomerContact> byUid = <String, CustomerContact>{};
    for (final CustomerContact item in items) {
      if (item.uid.isEmpty) {
        byUid[item.uid] = item;
        continue;
      }
      final CustomerContact? existing = byUid[item.uid];
      if (existing == null || _remoteWins(item, existing)) {
        byUid[item.uid] = item;
      }
    }
    return byUid.values.toList(growable: false);
  }

  static bool _remoteWins(
    CustomerContact remote,
    CustomerContact local,
  ) {
    if (remote.updatedAt.isAfter(local.updatedAt)) return true;
    if (remote.updatedAt.isBefore(local.updatedAt)) return false;
    if (remote.version != local.version) {
      return remote.version > local.version;
    }
    // 同版本同时间：PC Hub 为准。
    return true;
  }

  static bool _localWins(
    CustomerContact remote,
    CustomerContact local,
  ) {
    if (local.updatedAt.isAfter(remote.updatedAt)) return true;
    if (local.updatedAt.isBefore(remote.updatedAt)) return false;
    return local.version > remote.version;
  }
}
