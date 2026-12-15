import 'package:auto_call_contract/auto_call_contract.dart';

import 'MobileDataWiper.dart';
import 'PcHubAutoSync.dart';
import 'RemoteWipeMarkerStore.dart';

/// 手机端远程擦除编排：暂停同步、可选拉取、擦除、回执。
class RemoteWipeCoordinator {
  RemoteWipeCoordinator({
    required PcHubAutoSync autoSync,
    required MobileDataWiper wiper,
    required RemoteWipeMarkerStore markerStore,
    required void Function(Map<String, dynamic> message) send,
    Future<void> Function()? onWiped,
  })  : _autoSync = autoSync,
        _wiper = wiper,
        _markerStore = markerStore,
        _send = send,
        _onWiped = onWiped;

  final PcHubAutoSync _autoSync;
  final MobileDataWiper _wiper;
  final RemoteWipeMarkerStore _markerStore;
  final void Function(Map<String, dynamic> message) _send;
  final Future<void> Function()? _onWiped;

  bool _busy = false;

  Future<void> handle(Map<String, dynamic> message) async {
    if (_busy) return;
    _busy = true;
    try {
      final String wipeId = '${message['wipeId'] ?? ''}'.trim();
      final bool pullFirst = message['pullFirst'] == true;
      int pulled = 0;
      bool ok = false;
      bool wipeStarted = false;
      String error = '';
      try {
        // 可选拉取必须在阻断普通同步之前执行。
        if (pullFirst) {
          final ({bool ok, int pushed, int pulled}) result =
              await _autoSync.forceSync();
          pulled = result.pulled;
          if (!result.ok) {
            throw StateError('先拉取未同步数据失败');
          }
        }
        await _markerStore.markPending(wipeId);
        _autoSync.setWipeBlocked(true);
        wipeStarted = true;
        await _wiper.wipe(MobileDataClearScope.remoteWipe);
        ok = true;
      } catch (e) {
        // 只回传错误类型，不把本地路径或堆栈带到 PC。
        error = '手机端擦除失败（${e.runtimeType}）';
      }
      try {
        _send(<String, dynamic>{
          'type': SyncProtocol.msgWipeAck,
          'wipeId': wipeId,
          'ok': ok,
          'pulled': pulled,
          if (error.isNotEmpty) 'message': error,
        });
      } catch (_) {
        // 回执发送失败时，PC 会保留待执行状态；手机重启会按恢复标记补做清空，
        // 但重新配对后才能让 PC 再次收到回执。
      }
      if (ok) {
        await _markerStore.clear();
        // 给 ack 一点发送时间，再关闭长连接。
        await Future<void>.delayed(const Duration(milliseconds: 80));
        await _autoSync.stop();
        await _onWiped?.call();
      } else if (!wipeStarted) {
        // 尚未开始擦除（例如拉取失败），允许用户恢复普通同步后重试。
        _autoSync.setWipeBlocked(false);
      }
    } finally {
      _busy = false;
    }
  }

  /// 应用启动时补做中断的远程擦除；本地按恢复标记继续清理，
  /// PC 的待执行状态需在手机重新配对后重试。
  Future<void> resumePendingWipeIfNeeded() async {
    final String? wipeId = await _markerStore.loadWipeId();
    if (wipeId == null || wipeId.isEmpty) return;
    _autoSync.setWipeBlocked(true);
    await _wiper.wipe(MobileDataClearScope.remoteWipe);
    await _markerStore.clear();
    await _autoSync.stop();
    await _onWiped?.call();
  }
}
