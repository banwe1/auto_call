import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/device/pc_device_registry.dart';
import 'package:auto_call_pc/pc_hub/device/pc_device_registry_storage.dart';
import 'package:auto_call_pc/pc_hub/device/pc_device_token_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PcHubDeviceRegistry', () {
    test('首次加载生成本机 UUID，重启后复用', () async {
      final InMemoryPcHubDeviceRegistryStorage storage =
          InMemoryPcHubDeviceRegistryStorage();
      final InMemoryPcHubIdentityMirror mirror = InMemoryPcHubIdentityMirror();

      final PcHubDeviceRegistry first = PcHubDeviceRegistry(
        storage: storage,
        identityMirror: mirror,
      );
      await first.load();
      final String firstId = first.localIdentity.deviceId;
      expect(isValidDeviceUuid(firstId), isTrue);
      await first.saveNow();
      first.dispose();

      final PcHubDeviceRegistry second = PcHubDeviceRegistry(
        storage: storage,
        identityMirror: mirror,
      );
      await second.load();
      expect(second.localIdentity.deviceId, firstId);
      second.dispose();
    });

    test('批准、重命名、拉黑、解除与删除', () async {
      final PcHubDeviceRegistry registry = PcHubDeviceRegistry(
        storage: InMemoryPcHubDeviceRegistryStorage(),
        identityMirror: InMemoryPcHubIdentityMirror(),
      );
      await registry.load();
      final String deviceId = generateDeviceUuidV4();

      await registry.approve(deviceId, alias: '小明的手机', ip: '192.168.2.31');
      expect(registry.isTrusted(deviceId), isTrue);
      expect(registry.byDeviceId(deviceId)!.lastIp, '192.168.2.31');

      await registry.rename(deviceId, '备用手机');
      expect(registry.byDeviceId(deviceId)!.displayAlias, '备用手机');
      expect(registry.byDeviceId(deviceId)!.nameIsCustom, isTrue);

      await registry.addToBlacklist(deviceId);
      expect(registry.isBlacklisted(deviceId), isTrue);
      expect(registry.isTrusted(deviceId), isFalse);
      expect(await registry.removeRecord(deviceId), isFalse);

      await registry.unblock(deviceId);
      expect(registry.isBlacklisted(deviceId), isFalse);
      expect(await registry.removeRecord(deviceId), isTrue);
      expect(registry.byDeviceId(deviceId), isNull);
      registry.dispose();
    });

    test('上报名称只在不自定义时更新 alias', () async {
      final PcHubDeviceRegistry registry = PcHubDeviceRegistry(
        storage: InMemoryPcHubDeviceRegistryStorage(),
        identityMirror: InMemoryPcHubIdentityMirror(),
      );
      await registry.load();
      final String deviceId = generateDeviceUuidV4();
      await registry.approve(deviceId, alias: '手机', ip: '10.0.0.2');

      PcDeviceRecord record = registry.byDeviceId(deviceId)!;
      await registry.touchConnected(
        record,
        ip: '10.0.0.3',
        reportedName: '新名字',
      );
      expect(registry.byDeviceId(deviceId)!.displayAlias, '新名字');
      expect(registry.byDeviceId(deviceId)!.lastIp, '10.0.0.3');

      await registry.rename(deviceId, '自定义名');
      record = registry.byDeviceId(deviceId)!;
      await registry.touchConnected(
        record,
        ip: '10.0.0.4',
        reportedName: '又被改回',
      );
      expect(registry.byDeviceId(deviceId)!.displayAlias, '自定义名');
      registry.dispose();
    });

    test('远程擦除状态持久化：pending -> dispatched -> completed', () async {
      final InMemoryPcHubDeviceRegistryStorage storage =
          InMemoryPcHubDeviceRegistryStorage();
      final PcHubDeviceRegistry registry = PcHubDeviceRegistry(
        storage: storage,
        identityMirror: InMemoryPcHubIdentityMirror(),
      );
      await registry.load();
      final String deviceId = generateDeviceUuidV4();
      await registry.approve(deviceId, alias: '待擦除手机', ip: '10.0.0.8');

      await registry.markWipePending(deviceId, wipeId: 'wipe-1');
      expect(
        registry.byDeviceId(deviceId)!.wipeStatus,
        PcDeviceWipeStatus.pending,
      );
      expect(registry.byDeviceId(deviceId)!.hasPendingWipe, isTrue);

      await registry.markWipeDispatched(deviceId, wipeId: 'wipe-1');
      expect(
        registry.byDeviceId(deviceId)!.wipeStatus,
        PcDeviceWipeStatus.dispatched,
      );
      await registry.saveNow();

      final PcHubDeviceRegistry reloaded = PcHubDeviceRegistry(
        storage: storage,
        identityMirror: InMemoryPcHubIdentityMirror(),
      );
      await reloaded.load();
      expect(
        reloaded.byDeviceId(deviceId)!.wipeStatus,
        PcDeviceWipeStatus.dispatched,
      );
      expect(reloaded.byDeviceId(deviceId)!.wipeId, 'wipe-1');
      expect(reloaded.isTrusted(deviceId), isTrue);
      reloaded.dispose();

      final DateTime at = DateTime.utc(2026, 12, 15, 10);
      await registry.markWipeCompleted(deviceId, at: at);
      expect(
        registry.byDeviceId(deviceId)!.wipeStatus,
        PcDeviceWipeStatus.completed,
      );
      expect(registry.byDeviceId(deviceId)!.lastWipedAt, at);
      expect(registry.isTrusted(deviceId), isFalse);
      expect(registry.byDeviceId(deviceId)!.hasPendingWipe, isFalse);
      registry.dispose();
    });

    test('同步模式默认 manual，可切换并持久化', () async {
      final InMemoryPcHubDeviceRegistryStorage storage =
          InMemoryPcHubDeviceRegistryStorage();
      final PcHubDeviceRegistry registry = PcHubDeviceRegistry(
        storage: storage,
        identityMirror: InMemoryPcHubIdentityMirror(),
      );
      await registry.load();
      final String deviceId = generateDeviceUuidV4();
      await registry.approve(deviceId, alias: '同步手机', ip: '10.0.0.9');

      // 新设备默认手动。
      expect(
        registry.byDeviceId(deviceId)!.syncMode,
        SyncProtocol.syncModeManual,
      );

      final bool ok = await registry.setSyncMode(
        deviceId,
        SyncProtocol.syncModeAuto,
        version: 100,
      );
      expect(ok, isTrue);
      expect(
        registry.byDeviceId(deviceId)!.syncMode,
        SyncProtocol.syncModeAuto,
      );
      expect(registry.byDeviceId(deviceId)!.syncModeVersion, 100);
      await registry.saveNow();

      final PcHubDeviceRegistry reloaded = PcHubDeviceRegistry(
        storage: storage,
        identityMirror: InMemoryPcHubIdentityMirror(),
      );
      await reloaded.load();
      expect(
        reloaded.byDeviceId(deviceId)!.syncMode,
        SyncProtocol.syncModeAuto,
      );
      expect(reloaded.byDeviceId(deviceId)!.syncModeVersion, 100);
      reloaded.dispose();
      registry.dispose();
    });
  });

  group('PcHubDeviceTokenStore', () {
    test('签发后可按 deviceId / token 双向查找', () async {
      final InMemoryPcHubDeviceTokenStore store =
          InMemoryPcHubDeviceTokenStore();
      final String deviceId = generateDeviceUuidV4();
      final String token = await store.issueToken(deviceId);

      expect(token, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(await store.tokenFor(deviceId), token);
      expect(await store.deviceIdForToken(token), deviceId);

      final String second = await store.issueToken(deviceId);
      expect(second, isNot(token));
      expect(await store.deviceIdForToken(token), isNull);
      expect(await store.deviceIdForToken(second), deviceId);
    });

    test('删除后 token 失效', () async {
      final InMemoryPcHubDeviceTokenStore store =
          InMemoryPcHubDeviceTokenStore();
      final String deviceId = generateDeviceUuidV4();
      final String token = await store.issueToken(deviceId);
      await store.removeToken(deviceId);
      expect(await store.tokenFor(deviceId), isNull);
      expect(await store.deviceIdForToken(token), isNull);
    });
  });
}
