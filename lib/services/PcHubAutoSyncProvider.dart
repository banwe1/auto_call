import 'dart:async';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../stores/StorageService.dart';
import '../viewmodels/BatchProvider.dart';
import '../viewmodels/Customer.dart';
import '../viewmodels/CustomerProvider.dart';
import 'BatchService.dart';
import 'CallLogCacheStore.dart';
import 'CallLogSyncService.dart';
import 'CustomerSyncService.dart';
import 'DeviceTelemetry.dart';
import 'DialChannel.dart';
import 'DialHistoryStore.dart';
import 'DialServiceEngine.dart';
import 'MobileDataWiper.dart';
import 'NumberMeta.dart';
import 'PcHubAutoSync.dart';
import 'PcHubClient.dart';
import 'PcHubCommandHandler.dart';
import 'PcHubLiveSync.dart';
import 'PcHubManualSync.dart';
import 'PcHubOutbox.dart';
import 'PcHubSettingsStore.dart';
import 'PcHubSyncService.dart';
import 'RemoteWipeCoordinator.dart';
import 'RemoteWipeMarkerStore.dart';

/// 设置存储单例：配对页与自动同步共用同一实例，避免缓存不一致。
final pcHubSettingsStoreProvider = Provider<PcHubSettingsStore>(
  (ref) => PcHubSettingsStore(),
);

/// 待推送队列单例。
final pcHubOutboxProvider = Provider<PcHubOutbox>((ref) => PcHubOutbox());

/// 通话记录缓存单例：保存从 PC 拉回 / 合并后的完整视图。
final callLogCacheStoreProvider = Provider<CallLogCacheStore>(
  (ref) => CallLogCacheStore(),
);

/// 远程擦除恢复标记单例。
final remoteWipeMarkerStoreProvider = Provider<RemoteWipeMarkerStore>(
  (ref) => RemoteWipeMarkerStore(),
);

/// 手机端统一数据擦除服务。
final mobileDataWiperProvider = Provider<MobileDataWiper>((ref) {
  final StorageService storage = ref.watch(storageServiceProvider);
  final BatchService batchService = ref.watch(batchServiceProvider);
  final CallLogCacheStore callLogCache = ref.watch(callLogCacheStoreProvider);
  final PcHubOutbox outbox = ref.watch(pcHubOutboxProvider);
  final PcHubSettingsStore store = ref.watch(pcHubSettingsStoreProvider);
  return MobileDataWiper(
    clearCustomers: storage.clearAllCustomers,
    clearBatches: batchService.clearAll,
    clearCallLogs: callLogCache.clear,
    clearOutbox: outbox.clear,
    resetSyncState: store.resetSyncState,
    clearPairing: store.clear,
    onChanged: () async {
      await ref.read(customerListProvider.notifier).loadCustomers();
      await ref.read(batchProvider.notifier).refresh();
    },
  );
});

/// 汇总本地通话记录：原生拨号历史（事实源）∪ 应用层缓存（PC 拉回/补录）。
///
/// 原生只读、且只保留最近若干条，因此把缓存一并并入，保证两端数据都不丢。
Future<List<CallLog>> _loadLocalCallLogs(CallLogCacheStore cache) async {
  final List<CallLog> native = <CallLog>[];
  try {
    final Map<String, dynamic> raw = await DialChannel.getDialHistory();
    for (final DialRecord record in DialHistoryData.fromMap(raw).records) {
      native.add(CallLogSyncService.toRecord(record));
    }
  } catch (_) {
    // 非 Android 平台或原生不可用：只用缓存。
  }
  final List<CallLog> cached = await cache.loadAll();
  return CallLogSyncService.mergeEvents(native, cached);
}

/// 手动「上传 / 拉取」编排：只触发单次 Push 或 Pull，与自动同步解耦。
final pcHubManualSyncProvider = Provider<PcHubManualSync>((ref) {
  final StorageService storage = ref.watch(storageServiceProvider);
  final PcHubSettingsStore store = ref.watch(pcHubSettingsStoreProvider);
  final BatchService batchService = ref.watch(batchServiceProvider);
  final CallLogCacheStore callLogCache = ref.watch(callLogCacheStoreProvider);
  return PcHubManualSync(
    clientBuilder: () async {
      final PcHubSettings settings = await store.load();
      final Uri? base = settings.baseUri;
      final String? token = settings.token;
      if (base == null || token == null || token.isEmpty) return null;
      final PcHubDeviceIdentity identity = await store.loadIdentity();
      return PcHubClient(
        baseUri: base,
        token: token,
        deviceId: identity.deviceId,
        deviceName: identity.name,
      );
    },
    loadAll: storage.getAllCustomers,
    saveAll: storage.saveCustomers,
    lastSyncedAt: () async => (await store.load()).lastSyncAt,
    loadBatches: batchService.loadAll,
    mergeBatches: (List<DialBatch> batches) =>
        batchService.mergeRemote(batches),
    loadCallLogs: () => _loadLocalCallLogs(callLogCache),
    mergeCallLogs: (List<CallLog> calls) => callLogCache.saveAll(calls),
    onChanged: () async {
      await store.saveLastSyncAt(DateTime.now());
      await ref.read(customerListProvider.notifier).loadCustomers();
      await ref.read(batchProvider.notifier).refresh();
    },
  );
});

/// 自动同步编排：WebSocket 实时触发 + 定时兜底 + 失败退避与离线队列。
final pcHubAutoSyncProvider = Provider<PcHubAutoSync>((ref) {
  final StorageService storage = ref.watch(storageServiceProvider);
  final PcHubSettingsStore store = ref.watch(pcHubSettingsStoreProvider);
  final PcHubOutbox outbox = ref.watch(pcHubOutboxProvider);
  final MobileDataWiper wiper = ref.watch(mobileDataWiperProvider);
  final RemoteWipeMarkerStore wipeMarker = ref.watch(
    remoteWipeMarkerStoreProvider,
  );

  Future<void> refreshAfterWipe() async {
    await ref.read(customerListProvider.notifier).loadCustomers();
    await ref.read(batchProvider.notifier).refresh();
  }

  late final PcHubAutoSync coordinator;
  // 当前活动的命令处理器；连接重建时替换并释放旧的，避免重复上报。
  PcHubCommandHandler? commandHandler;
  // 拨号运行状态一变就通知处理器补发状态（内部 400ms 节流）。
  ref.listen<DialRuntime>(dialEngineProvider,
      (DialRuntime? previous, DialRuntime next) {
    commandHandler?.onRuntimeChanged();
  });
  RemoteWipeCoordinator buildWipe(
    void Function(Map<String, dynamic> message) send,
  ) {
    return RemoteWipeCoordinator(
      autoSync: coordinator,
      wiper: wiper,
      markerStore: wipeMarker,
      send: send,
      onWiped: refreshAfterWipe,
    );
  }

  coordinator = PcHubAutoSync(
    loadSettings: store.load,
    loadIdentity: store.loadIdentity,
    batteryLevelLoader: DeviceTelemetry.batteryLevel,
    outbox: outbox,
    saveMode: (PcHubSyncMode mode, int version) =>
        store.saveSyncMode(mode, version: version),
    liveSyncBuilder: (Future<Uri> Function() endpoint) => PcHubLiveSync(
      endpoint: endpoint,
      deviceIdLoader: () async => (await store.loadIdentity()).deviceId,
      deviceNameLoader: () async => (await store.loadIdentity()).name,
      telemetryLoader: DeviceTelemetry.snapshot,
      onRecords: (List<CustomerSyncRecord> _) async {
        coordinator.notifyRemoteChanged();
      },
      onSyncRequest: () => coordinator.forceSync(),
      onSyncMode: (String mode, int version) =>
          coordinator.applyPeerMode(mode, version),
    ),
    onLiveCreated: (PcHubLiveSync live) {
      commandHandler?.dispose();
      final PcHubCommandHandler handler = PcHubCommandHandler(
        ref: ref,
        send: live.sendMessage,
      );
      commandHandler = handler;
      live.onCommand = handler.handle;
      live.onWipeRequest = buildWipe(live.sendMessage).handle;
      // 连接建立后恢复上次未启动的待启动批次（仅装载，不自动拨号）。
      unawaited(handler.restorePending());
    },
    runSync: (PcHubClient client) async {
      final PcHubSettings settings = await store.load();
      final BatchService batchService = ref.read(batchServiceProvider);
      final CallLogCacheStore callLogCache =
          ref.read(callLogCacheStoreProvider);
      final PcHubSyncService service = PcHubSyncService(
        gateway: client,
        loadAll: storage.getAllCustomers,
        saveAll: storage.saveCustomers,
        outbox: outbox,
        batchGateway: client,
        loadBatches: batchService.loadAll,
        mergeBatches: (List<DialBatch> batches) =>
            batchService.mergeRemote(batches),
        callLogGateway: client,
        loadCallLogs: () => _loadLocalCallLogs(callLogCache),
        mergeCallLogs: (List<CallLog> calls) => callLogCache.saveAll(calls),
      );
      final PcHubSyncOutcome outcome = await service.sync(
        since: settings.lastSyncAt,
      );
      await store.saveLastSyncAt(DateTime.now());
      // 同步会改写本地数据，刷新列表让界面立即反映。
      await ref.read(customerListProvider.notifier).loadCustomers();
      await ref.read(batchProvider.notifier).refresh();
      return outcome;
    },
    pendingUids: () async {
      final PcHubSettings settings = await store.load();
      final DateTime? since = settings.lastSyncAt;
      final List<Customer> all = await storage.getAllCustomers();
      return all.where((Customer customer) {
        final DateTime? updatedAt = NumberMeta.updatedAtOf(customer);
        // 没有时间戳的老数据无法判断，保守地排进队列。
        return since == null || updatedAt == null || updatedAt.isAfter(since);
      }).map(NumberMeta.uidOf);
    },
  );
  // 上次远程擦除若中途退出，启动时先补做，避免带着半清数据继续同步。
  unawaited(buildWipe((_) {}).resumePendingWipeIfNeeded());
  ref.onDispose(() {
    commandHandler?.dispose();
    unawaited(coordinator.dispose());
  });
  return coordinator;
});
