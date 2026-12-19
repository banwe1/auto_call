import 'dart:async';
import 'dart:convert';

import 'package:auto_call/services/CustomerSyncService.dart';
import 'package:auto_call/services/PcHubAutoSync.dart';
import 'package:auto_call/services/PcHubClient.dart';
import 'package:auto_call/services/PcHubLiveSync.dart';
import 'package:auto_call/services/PcHubOutbox.dart';
import 'package:auto_call/services/PcHubSettingsStore.dart';
import 'package:auto_call/services/PcHubSyncService.dart';
import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeSocket implements PcHubLiveSocket {
  final StreamController<dynamic> controller = StreamController<dynamic>();
  final List<String> sent = <String>[];

  @override
  Stream<dynamic> get messages => controller.stream;

  @override
  void send(String data) => sent.add(data);

  @override
  Future<void> close() async {
    if (!controller.isClosed) await controller.close();
  }
}

const PcHubSyncOutcome _noop = PcHubSyncOutcome(
  pulled: 0,
  pushed: 0,
  remoteNewer: 0,
  localNewer: 0,
);

PcHubSettings _paired() => const PcHubSettings(
      baseUrl: 'http://127.0.0.1:47832',
      token: 'token-1', // security-ignore 单元测试占位凭据，非真实通行证
    );

Map<String, dynamic> _recordJson(String uid) {
  return CustomerSyncRecord.fromContact(
    CustomerContact(
      uid: uid,
      name: '张三',
      phone: '13800000001',
      tag: '客户',
      rating: 1,
      createdAt: DateTime(2026, 1, 1),
      note: <String, dynamic>{'uid': uid},
      version: 1,
      updatedAt: DateTime(2026, 1, 2),
    ),
  ).toJson();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('PcHubOutbox', () {
    test('去重、持久化与清空', () async {
      final PcHubOutbox outbox = PcHubOutbox();
      await outbox.load();
      await outbox.add(<String>['a', 'b', 'a', '  ']);
      expect(outbox.pendingCount.value, 2);
      expect(outbox.uids, <String>{'a', 'b'});

      final PcHubOutbox reloaded = PcHubOutbox();
      await reloaded.load();
      expect(reloaded.uids, <String>{'a', 'b'});

      await outbox.removeAll(<String>['a']);
      expect(outbox.pendingCount.value, 1);
      await outbox.clear();
      expect(outbox.pendingCount.value, 0);

      final PcHubOutbox empty = PcHubOutbox();
      await empty.load();
      expect(empty.uids, isEmpty);
    });
  });

  group('PcHubAutoSync', () {
    test('未配对时保持 unpaired 且不触发同步', () async {
      int runs = 0;
      final PcHubAutoSync coordinator = PcHubAutoSync(
        loadSettings: () async => const PcHubSettings(),
        runSync: (PcHubClient client) async {
          runs++;
          return _noop;
        },
        pendingUids: () async => <String>[],
      );
      addTearDown(coordinator.dispose);

      await coordinator.start();
      expect(coordinator.phase.value, PcHubAutoSyncPhase.unpaired);
      await coordinator.syncNow();
      expect(runs, 0);
    });

    test('已配对时按调用同步并记录成功时间', () async {
      int runs = 0;
      final PcHubAutoSync coordinator = PcHubAutoSync(
        loadSettings: () async => _paired(),
        runSync: (PcHubClient client) async {
          runs++;
          return _noop;
        },
        pendingUids: () async => <String>[],
        interval: const Duration(hours: 1),
      );
      addTearDown(coordinator.dispose);

      await coordinator.start();
      expect(coordinator.phase.value, PcHubAutoSyncPhase.ready);
      await coordinator.syncNow();

      expect(runs, 1);
      expect(coordinator.phase.value, PcHubAutoSyncPhase.ready);
      expect(coordinator.lastSyncedAt.value, isNotNull);
      expect(coordinator.lastError.value, isNull);
    });

    test('失败时进入退避并记录待推送 UID', () async {
      final PcHubOutbox outbox = PcHubOutbox();
      int runs = 0;
      final PcHubAutoSync coordinator = PcHubAutoSync(
        loadSettings: () async => _paired(),
        runSync: (PcHubClient client) async {
          runs++;
          throw const PcHubException('离线');
        },
        pendingUids: () async => <String>['u1', 'u2'],
        outbox: outbox,
        interval: const Duration(hours: 1),
        retryBase: const Duration(milliseconds: 30),
        retryMax: const Duration(milliseconds: 60),
      );
      addTearDown(coordinator.dispose);

      await coordinator.start();
      await coordinator.setLocalMode(PcHubSyncMode.auto);
      await coordinator.syncNow();

      expect(coordinator.phase.value, PcHubAutoSyncPhase.retrying);
      expect(coordinator.lastError.value, contains('离线'));
      expect(outbox.uids, containsAll(<String>['u1', 'u2']));

      await Future<void>.delayed(const Duration(milliseconds: 120));
      // 退避到期后自动重试。
      expect(runs, greaterThanOrEqualTo(2));
    });

    test('forceSync 返回本次推/拉条数供 PC 回执', () async {
      final PcHubAutoSync coordinator = PcHubAutoSync(
        loadSettings: () async => _paired(),
        runSync: (PcHubClient client) async => const PcHubSyncOutcome(
          pulled: 2,
          pushed: 3,
          remoteNewer: 2,
          localNewer: 3,
        ),
        pendingUids: () async => <String>[],
        interval: const Duration(hours: 1),
      );
      addTearDown(coordinator.dispose);

      await coordinator.start();
      final ({bool ok, int pushed, int pulled}) result =
          await coordinator.forceSync();

      expect(result.ok, isTrue);
      expect(result.pushed, 3);
      expect(result.pulled, 2);
    });

    test('收到广播后去抖触发一次同步', () async {
      final _FakeSocket socket = _FakeSocket();
      int runs = 0;
      late PcHubAutoSync coordinator;
      coordinator = PcHubAutoSync(
        loadSettings: () async => _paired(),
        runSync: (PcHubClient client) async {
          runs++;
          return _noop;
        },
        pendingUids: () async => <String>[],
        interval: const Duration(hours: 1),
        liveDebounce: const Duration(milliseconds: 30),
        liveSyncBuilder: (Future<Uri> Function() endpoint) => PcHubLiveSync(
          endpoint: endpoint,
          onRecords: (_) async => coordinator.notifyRemoteChanged(),
          connect: (Uri uri) async => socket,
          heartbeat: const Duration(seconds: 30),
        ),
      );
      addTearDown(coordinator.dispose);

      await coordinator.start();
      await coordinator.setLocalMode(PcHubSyncMode.auto);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(coordinator.liveStatus.value, PcHubLiveStatus.online);

      socket.controller.add(
        jsonEncode(<String, dynamic>{
          'type': 'changes',
          'records': <Map<String, dynamic>>[_recordJson('u1')],
        }),
      );
      socket.controller.add(
        jsonEncode(<String, dynamic>{
          'type': 'changes',
          'records': <Map<String, dynamic>>[_recordJson('u2')],
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 90));

      // 两次广播落在同一去抖窗口内，只同步一次。
      expect(runs, 1);
    });
    test('远程擦除阻断普通同步，解除后恢复', () async {
      int runs = 0;
      final PcHubAutoSync coordinator = PcHubAutoSync(
        loadSettings: () async => _paired(),
        runSync: (PcHubClient client) async {
          runs++;
          return _noop;
        },
        pendingUids: () async => <String>[],
        interval: const Duration(hours: 1),
      );
      addTearDown(coordinator.dispose);

      await coordinator.start();
      coordinator.setWipeBlocked(true);
      expect(coordinator.wipeBlocked, isTrue);
      final ({bool ok, int pushed, int pulled}) blocked =
          await coordinator.forceSync();
      expect(blocked.ok, isFalse);
      await coordinator.syncNow();
      expect(runs, 0);

      coordinator.setWipeBlocked(false);
      final ({bool ok, int pushed, int pulled}) resumed =
          await coordinator.forceSync();
      expect(resumed.ok, isTrue);
      expect(runs, 1);
    });

    test('默认手动：收到广播不自动同步', () async {
      final _FakeSocket socket = _FakeSocket();
      int runs = 0;
      late PcHubAutoSync coordinator;
      coordinator = PcHubAutoSync(
        loadSettings: () async => _paired(),
        runSync: (PcHubClient client) async {
          runs++;
          return _noop;
        },
        pendingUids: () async => <String>[],
        interval: const Duration(hours: 1),
        liveDebounce: const Duration(milliseconds: 30),
        liveSyncBuilder: (Future<Uri> Function() endpoint) => PcHubLiveSync(
          endpoint: endpoint,
          onRecords: (_) async => coordinator.notifyRemoteChanged(),
          connect: (Uri uri) async => socket,
          heartbeat: const Duration(seconds: 30),
        ),
      );
      addTearDown(coordinator.dispose);

      await coordinator.start();
      expect(coordinator.syncMode.value, PcHubSyncMode.manual);
      socket.controller.add(
        jsonEncode(<String, dynamic>{
          'type': 'changes',
          'records': <Map<String, dynamic>>[_recordJson('u1')],
        }),
      );
      await Future<void>.delayed(const Duration(milliseconds: 90));
      // 手动模式下广播不触发自动同步。
      expect(runs, 0);
    });

    test('手动模式立即同步可执行一次', () async {
      int runs = 0;
      final PcHubAutoSync coordinator = PcHubAutoSync(
        loadSettings: () async => _paired(),
        runSync: (PcHubClient client) async {
          runs++;
          return _noop;
        },
        pendingUids: () async => <String>[],
        interval: const Duration(hours: 1),
      );
      addTearDown(coordinator.dispose);

      await coordinator.start();
      expect(coordinator.syncMode.value, PcHubSyncMode.manual);
      await coordinator.syncNow();
      expect(runs, 1);
      expect(coordinator.phase.value, PcHubAutoSyncPhase.ready);
    });
  });
}
