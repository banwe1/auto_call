import 'dart:async';
import 'dart:convert';

import 'package:auto_call/services/CustomerSyncService.dart';
import 'package:auto_call/services/PcHubLiveSync.dart';
import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeSocket implements PcHubLiveSocket {
  final StreamController<dynamic> controller = StreamController<dynamic>();
  final List<String> sent = <String>[];
  bool closed = false;

  @override
  Stream<dynamic> get messages => controller.stream;

  @override
  void send(String data) => sent.add(data);

  @override
  Future<void> close() async {
    closed = true;
    if (!controller.isClosed) await controller.close();
  }
}

Map<String, dynamic> _contactJson({String uid = 'u1'}) {
  return CustomerSyncRecord.fromContact(
    CustomerContact(
      uid: uid,
      name: '张三',
      phone: '13800000001',
      tag: '客户',
      rating: 1,
      createdAt: DateTime(2026, 1, 1),
      note: <String, dynamic>{'uid': uid, 'type': 'A'},
      version: 1,
      updatedAt: DateTime(2026, 1, 2),
    ),
  ).toJson();
}

void main() {
  test('uriFor 按协议选择 ws/wss 并保留反向代理前缀', () {
    final Uri http = PcHubLiveSync.uriFor(
      Uri.parse('http://192.168.1.5:47832'),
      't1',
    );
    expect(http.scheme, 'ws');
    expect(http.host, '192.168.1.5');
    expect(http.port, 47832);
    expect(http.path, SyncProtocol.websocketPath);
    expect(http.queryParameters['token'], 't1');

    final Uri https = PcHubLiveSync.uriFor(
      Uri.parse('https://pchub.example.com/api'),
      't2',
    );
    expect(https.scheme, 'wss');
    expect(https.path, '/api${SyncProtocol.websocketPath}');
  });

  test('连接建立后上报设备遥测', () async {
    final _FakeSocket socket = _FakeSocket();
    final PcHubLiveSync sync = PcHubLiveSync(
      endpoint: () async => Uri.parse('ws://127.0.0.1:1/ws'),
      onRecords: (List<CustomerSyncRecord> records) async {},
      connect: (Uri uri) async => socket,
      heartbeat: const Duration(seconds: 30),
      telemetryLoader: () async => <String, dynamic>{
        'batteryLevel': 82,
        'systemVersion': 'Android 14',
      },
    );
    addTearDown(sync.dispose);

    await sync.start();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final List<dynamic> types =
        socket.sent.map((String raw) => jsonDecode(raw)['type']).toList();
    expect(types, contains(SyncProtocol.msgDeviceTelemetry));
    final Map<String, dynamic> telemetry = socket.sent
        .map((String raw) => jsonDecode(raw) as Map<String, dynamic>)
        .firstWhere((Map<String, dynamic> body) =>
            body['type'] == SyncProtocol.msgDeviceTelemetry);
    expect(telemetry['batteryLevel'], 82);
    expect(telemetry['systemVersion'], 'Android 14');
  });

  test('收到 latency_ping 时回传 latency_pong', () async {
    final _FakeSocket socket = _FakeSocket();
    final PcHubLiveSync sync = PcHubLiveSync(
      endpoint: () async => Uri.parse('ws://127.0.0.1:1/ws'),
      onRecords: (List<CustomerSyncRecord> records) async {},
      connect: (Uri uri) async => socket,
      heartbeat: const Duration(seconds: 30),
    );
    addTearDown(sync.dispose);

    await sync.start();
    socket.controller.add(
      jsonEncode(<String, dynamic>{
        'type': SyncProtocol.msgLatencyPing,
        'ts': '2026-12-13T00:00:00Z',
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final Map<String, dynamic> pong = socket.sent
        .map((String raw) => jsonDecode(raw) as Map<String, dynamic>)
        .firstWhere((Map<String, dynamic> body) =>
            body['type'] == SyncProtocol.msgLatencyPong);
    expect(pong['ts'], '2026-12-13T00:00:00Z');
  });

  test('收到 sync_request 时执行同步并回传 sync_request_ack', () async {
    final _FakeSocket socket = _FakeSocket();
    int calls = 0;
    final PcHubLiveSync sync = PcHubLiveSync(
      endpoint: () async => Uri.parse('ws://127.0.0.1:1/ws'),
      onRecords: (List<CustomerSyncRecord> records) async {},
      connect: (Uri uri) async => socket,
      heartbeat: const Duration(seconds: 30),
      onSyncRequest: () async {
        calls++;
        return (ok: true, pushed: 3, pulled: 2);
      },
    );
    addTearDown(sync.dispose);

    await sync.start();
    socket.controller.add(
      jsonEncode(<String, dynamic>{
        'type': SyncProtocol.msgSyncRequest,
        'requestId': 'r-1',
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(calls, 1);
    final Map<String, dynamic> ack = socket.sent
        .map((String raw) => jsonDecode(raw) as Map<String, dynamic>)
        .firstWhere((Map<String, dynamic> body) =>
            body['type'] == SyncProtocol.msgSyncRequestAck);
    expect(ack['requestId'], 'r-1');
    expect(ack['ok'], isTrue);
    expect(ack['pushed'], 3);
    expect(ack['pulled'], 2);
  });

  test('接收 sync_mode 下发时回调并回执，reportLocalMode 发送上报', () async {
    final _FakeSocket socket = _FakeSocket();
    final List<(String, int)> applied = <(String, int)>[];
    final PcHubLiveSync sync = PcHubLiveSync(
      endpoint: () async => Uri.parse('ws://127.0.0.1:1/ws'),
      onRecords: (List<CustomerSyncRecord> records) async {},
      connect: (Uri uri) async => socket,
      heartbeat: const Duration(seconds: 30),
      onSyncMode: (String mode, int version) async {
        applied.add((mode, version));
      },
    );
    addTearDown(sync.dispose);

    await sync.start();
    socket.controller.add(
      jsonEncode(<String, dynamic>{
        'type': SyncProtocol.msgSyncMode,
        'mode': SyncProtocol.syncModeAuto,
        'version': 123,
        'requestId': 'm-1',
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(applied, <(String, int)>[(SyncProtocol.syncModeAuto, 123)]);
    final Map<String, dynamic> ack = socket.sent
        .map((String raw) => jsonDecode(raw) as Map<String, dynamic>)
        .firstWhere((Map<String, dynamic> body) =>
            body['type'] == SyncProtocol.msgSyncModeAck);
    expect(ack['mode'], SyncProtocol.syncModeAuto);
    expect(ack['version'], 123);
    expect(ack['requestId'], 'm-1');

    sync.reportLocalMode(SyncProtocol.syncModeManual, 456);
    final Map<String, dynamic> set = socket.sent
        .map((String raw) => jsonDecode(raw) as Map<String, dynamic>)
        .firstWhere((Map<String, dynamic> body) =>
            body['type'] == SyncProtocol.msgSyncModeSet);
    expect(set['mode'], SyncProtocol.syncModeManual);
    expect(set['version'], 456);
  });

  test('收到 wipe_request 时交给远程擦除处理器', () async {
    final _FakeSocket socket = _FakeSocket();
    final List<Map<String, dynamic>> handled = <Map<String, dynamic>>[];
    final PcHubLiveSync sync = PcHubLiveSync(
      endpoint: () async => Uri.parse('ws://127.0.0.1:1/ws'),
      onRecords: (List<CustomerSyncRecord> records) async {},
      connect: (Uri uri) async => socket,
      heartbeat: const Duration(seconds: 30),
      onWipeRequest: (Map<String, dynamic> message) async {
        handled.add(message);
      },
    );
    addTearDown(sync.dispose);

    await sync.start();
    socket.controller.add(
      jsonEncode(<String, dynamic>{
        'type': SyncProtocol.msgWipeRequest,
        'wipeId': 'wipe-1',
        'pullFirst': true,
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(handled, hasLength(1));
    expect(handled.single['wipeId'], 'wipe-1');
    expect(handled.single['pullFirst'], isTrue);
  });

  test('连接后进入 online 并发送 ping', () async {
    final _FakeSocket socket = _FakeSocket();
    final PcHubLiveSync sync = PcHubLiveSync(
      endpoint: () async =>
          Uri.parse('ws://127.0.0.1:1${SyncProtocol.websocketPath}'),
      onRecords: (List<CustomerSyncRecord> records) async {},
      connect: (Uri uri) async => socket,
      heartbeat: const Duration(milliseconds: 200),
    );
    addTearDown(sync.dispose);

    await sync.start();
    expect(sync.status.value, PcHubLiveStatus.online);
    expect(socket.sent, isNotEmpty);
    // 连上后先发 hello 登记设备，再发首个 ping。
    expect(jsonDecode(socket.sent.first)['type'], SyncProtocol.msgHello);
    expect(
      socket.sent.map((String raw) => jsonDecode(raw)['type']),
      contains('ping'),
    );
  });

  test('收到 changes 广播时解析出记录', () async {
    final _FakeSocket socket = _FakeSocket();
    final List<CustomerSyncRecord> received = <CustomerSyncRecord>[];
    final PcHubLiveSync sync = PcHubLiveSync(
      endpoint: () async => Uri.parse('ws://127.0.0.1:1/ws'),
      onRecords: (List<CustomerSyncRecord> records) async {
        received.addAll(records);
      },
      connect: (Uri uri) async => socket,
      heartbeat: const Duration(seconds: 30),
    );
    addTearDown(sync.dispose);

    await sync.start();
    socket.controller.add(
      jsonEncode(<String, dynamic>{
        'type': 'changes',
        'records': <Map<String, dynamic>>[_contactJson()],
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(received, hasLength(1));
    expect(received.single.uid, 'u1');
    expect(received.single.phone, '13800000001');
  });

  test('没有 pong 时判定链路失效并重连', () async {
    int connects = 0;
    final PcHubLiveSync sync = PcHubLiveSync(
      endpoint: () async => Uri.parse('ws://127.0.0.1:1/ws'),
      onRecords: (List<CustomerSyncRecord> records) async {},
      connect: (Uri uri) async {
        connects++;
        return _FakeSocket();
      },
      heartbeat: const Duration(milliseconds: 60),
      pongTimeout: const Duration(milliseconds: 30),
      reconnectBase: const Duration(milliseconds: 20),
      reconnectMax: const Duration(milliseconds: 40),
    );
    addTearDown(sync.dispose);

    await sync.start();
    expect(connects, 1);
    await Future<void>.delayed(const Duration(milliseconds: 140));
    expect(connects, greaterThanOrEqualTo(2));
  });

  test('按时回 pong 则保持同一条连接', () async {
    int connects = 0;
    late _FakeSocket socket;
    final PcHubLiveSync sync = PcHubLiveSync(
      endpoint: () async => Uri.parse('ws://127.0.0.1:1/ws'),
      onRecords: (List<CustomerSyncRecord> records) async {},
      connect: (Uri uri) async {
        connects++;
        socket = _FakeSocket();
        return socket;
      },
      // 放宽时序余量：并行跑测试时真实计时器会抖动，余量过小会让 pong
      // 晚于 pongTimeout 到达，撞上已关闭的 controller 而产生偶发失败。
      heartbeat: const Duration(milliseconds: 400),
      pongTimeout: const Duration(milliseconds: 250),
      reconnectBase: const Duration(milliseconds: 20),
      reconnectMax: const Duration(milliseconds: 40),
    );
    addTearDown(sync.dispose);

    await sync.start();
    for (int i = 0; i < 4; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 180));
      // 断言前提是“pong 及时到达维持连接”，并非要求向已关闭的 socket 写入，
      // 因此显式判空，避免链路被判超时后此处抛出非预期异常。
      if (!socket.controller.isClosed) {
        socket.controller.add(jsonEncode(<String, dynamic>{'type': 'pong'}));
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(connects, 1);
    expect(sync.status.value, PcHubLiveStatus.online);
  });

  test('stop 之后不再重连', () async {
    int connects = 0;
    final PcHubLiveSync sync = PcHubLiveSync(
      endpoint: () async => Uri.parse('ws://127.0.0.1:1/ws'),
      onRecords: (List<CustomerSyncRecord> records) async {},
      connect: (Uri uri) async {
        connects++;
        return _FakeSocket();
      },
      heartbeat: const Duration(milliseconds: 40),
      reconnectBase: const Duration(milliseconds: 10),
      reconnectMax: const Duration(milliseconds: 20),
    );
    addTearDown(sync.dispose);

    await sync.start();
    await sync.stop();
    expect(sync.status.value, PcHubLiveStatus.stopped);
    final int afterStop = connects;
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(connects, afterStop);
  });

  test('服务端断开后自动重连', () async {
    int connects = 0;
    final List<_FakeSocket> sockets = <_FakeSocket>[];
    final PcHubLiveSync sync = PcHubLiveSync(
      endpoint: () async => Uri.parse('ws://127.0.0.1:1/ws'),
      onRecords: (List<CustomerSyncRecord> records) async {},
      connect: (Uri uri) async {
        connects++;
        final _FakeSocket socket = _FakeSocket();
        sockets.add(socket);
        return socket;
      },
      heartbeat: const Duration(seconds: 30),
      reconnectBase: const Duration(milliseconds: 10),
      reconnectMax: const Duration(milliseconds: 20),
    );
    addTearDown(sync.dispose);

    await sync.start();
    await sockets.first.close();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(connects, 2);
    expect(sync.status.value, PcHubLiveStatus.online);
  });
}
