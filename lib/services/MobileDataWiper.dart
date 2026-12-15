/// 手机端清空 / 远程擦除的作用域。
enum MobileDataClearScope {
  /// 只清业务数据与同步游标，保留配对与 Token。
  businessData,

  /// 只重置同步游标与待推送队列，不清业务数据。
  syncCache,

  /// 清业务数据、同步缓存、配对信息与 Token。
  unpairAndClear,

  /// 远程擦除：清业务数据、同步缓存、配对信息与 Token，保留设备身份。
  remoteWipe,
}

/// 手机端统一数据擦除服务；所有操作幂等，失败可由调用方重试。
class MobileDataWiper {
  MobileDataWiper({
    required Future<void> Function() clearCustomers,
    required Future<void> Function() clearBatches,
    required Future<void> Function() clearCallLogs,
    required Future<void> Function() clearOutbox,
    required Future<void> Function() resetSyncState,
    required Future<void> Function() clearPairing,
    Future<void> Function()? onChanged,
  })  : _clearCustomers = clearCustomers,
        _clearBatches = clearBatches,
        _clearCallLogs = clearCallLogs,
        _clearOutbox = clearOutbox,
        _resetSyncState = resetSyncState,
        _clearPairing = clearPairing,
        _onChanged = onChanged;

  final Future<void> Function() _clearCustomers;
  final Future<void> Function() _clearBatches;
  final Future<void> Function() _clearCallLogs;
  final Future<void> Function() _clearOutbox;
  final Future<void> Function() _resetSyncState;
  final Future<void> Function() _clearPairing;
  final Future<void> Function()? _onChanged;

  Future<void> wipe(MobileDataClearScope scope) async {
    switch (scope) {
      case MobileDataClearScope.syncCache:
        await _clearOutbox();
        await _resetSyncState();
        break;
      case MobileDataClearScope.businessData:
      case MobileDataClearScope.unpairAndClear:
      case MobileDataClearScope.remoteWipe:
        await _clearCustomers();
        await _clearBatches();
        await _clearCallLogs();
        await _clearOutbox();
        await _resetSyncState();
        if (scope != MobileDataClearScope.businessData) {
          await _clearPairing();
        }
        break;
    }
    await _onChanged?.call();
  }
}
