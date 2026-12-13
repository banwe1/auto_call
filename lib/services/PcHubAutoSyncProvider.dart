import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../stores/StorageService.dart';
import '../viewmodels/BatchProvider.dart';
import '../viewmodels/Customer.dart';
import '../viewmodels/CustomerProvider.dart';
import 'BatchService.dart';
import 'CustomerSyncService.dart';
import 'DeviceTelemetry.dart';
import 'NumberMeta.dart';
import 'PcHubAutoSync.dart';
import 'PcHubClient.dart';
import 'PcHubCommandHandler.dart';
import 'PcHubLiveSync.dart';
import 'PcHubManualSync.dart';
import 'PcHubOutbox.dart';
import 'PcHubSettingsStore.dart';
import 'PcHubSyncService.dart';

/// 设置存储单例：配对页与自动同步共用同一实例，避免缓存不一致。
final pcHubSettingsStoreProvider = Provider<PcHubSettingsStore>(
  (ref) => PcHubSettingsStore(),
);

/// 待推送队列单例。
final pcHubOutboxProvider = Provider<PcHubOutbox>((ref) => PcHubOutbox());

/// 手动「上传 / 拉取」编排：只触发单次 Push 或 Pull，与自动同步解耦。
final pcHubManualSyncProvider = Provider<PcHubManualSync>((ref) {
  final StorageService storage = ref.watch(storageServiceProvider);
  final PcHubSettingsStore store = ref.watch(pcHubSettingsStoreProvider);
  final BatchService batchService = ref.watch(batchServiceProvider);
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

  late final PcHubAutoSync coordinator;
  coordinator = PcHubAutoSync(
    loadSettings: store.load,
    loadIdentity: store.loadIdentity,
    batteryLevelLoader: DeviceTelemetry.batteryLevel,
    outbox: outbox,
    liveSyncBuilder: (Future<Uri> Function() endpoint) => PcHubLiveSync(
      endpoint: endpoint,
      deviceIdLoader: () async => (await store.loadIdentity()).deviceId,
      deviceNameLoader: () async => (await store.loadIdentity()).name,
      telemetryLoader: DeviceTelemetry.snapshot,
      onRecords: (List<CustomerSyncRecord> _) async {
        coordinator.notifyRemoteChanged();
      },
      onSyncRequest: () => coordinator.forceSync(),
    ),
    onLiveCreated: (PcHubLiveSync live) {
      final PcHubCommandHandler handler = PcHubCommandHandler(
        ref: ref,
        send: live.sendMessage,
      );
      live.onCommand = handler.handle;
    },
    runSync: (PcHubClient client) async {
      final PcHubSettings settings = await store.load();
      final BatchService batchService = ref.read(batchServiceProvider);
      final PcHubSyncService service = PcHubSyncService(
        gateway: client,
        loadAll: storage.getAllCustomers,
        saveAll: storage.saveCustomers,
        outbox: outbox,
        batchGateway: client,
        loadBatches: batchService.loadAll,
        mergeBatches: (List<DialBatch> batches) =>
            batchService.mergeRemote(batches),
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
  ref.onDispose(() => unawaited(coordinator.dispose()));
  return coordinator;
});
