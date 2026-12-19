import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/device/pc_device_registry.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:flutter_test/flutter_test.dart';

const String _pairingCode = '123456';

Future<(int, String)> _send(
  HttpClient client,
  String method,
  String url, {
  Map<String, dynamic>? body,
  String? token,
}) async {
  final HttpClientRequest request = await client.openUrl(
    method,
    Uri.parse(url),
  );
  if (token != null) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  }
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
  }
  final HttpClientResponse response = await request.close();
  final String text = await utf8.decoder.bind(response).join();
  return (response.statusCode, text);
}

PcHubServer _newServer() =>
    PcHubServer(port: 0, pairingCode: _pairingCode, autoApprovePairing: true);

Future<String> _pairDevice(
  HttpClient client,
  String base, {
  String? deviceId,
  String deviceName = '测试手机',
  String code = _pairingCode,
}) async {
  final String id = deviceId ?? generateDeviceUuidV4();
  final (int status, String body) = await _send(
    client,
    'POST',
    '$base${SyncProtocol.pairPath}',
    body: <String, dynamic>{
      'pairingCode': code,
      'deviceId': id,
      'deviceName': deviceName,
      'platform': 'android',
      'appVersion': '0.2.0',
      'systemVersion': 'Android 14',
      'batteryLevel': 80,
    },
  );
  expect(status, HttpStatus.ok, reason: body);
  final Map<String, dynamic> paired = jsonDecode(body) as Map<String, dynamic>;
  expect(paired['deviceId'], id);
  final String token =
      '${paired['token'] ?? ''}'; // security-ignore 测试读取服务端随机令牌，非硬编码凭据
  expect(token, isNotEmpty);
  return token;
}

CustomerContact _contact({
  String uid = 'u1',
  String name = '张三',
  int version = 1,
  DateTime? updatedAt,
}) {
  return CustomerContact(
    uid: uid,
    name: name,
    phone: '13800138000',
    tag: '客户',
    rating: 1,
    createdAt: DateTime.utc(2026, 12, 1, 9),
    note: <String, dynamic>{'uid': uid, 'version': version},
    version: version,
    updatedAt: updatedAt ?? DateTime.utc(2026, 12, 9, 10),
  );
}

Future<Map<String, dynamic>> _waitForMessage(
  List<Map<String, dynamic>> messages,
  String type, {
  Duration timeout = const Duration(seconds: 2),
}) async {
  final DateTime deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    for (final Map<String, dynamic> message in messages) {
      if (message['type'] == type) return message;
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  throw StateError(
    '等待 $type 超时，已收到：'
    '${messages.map((Map<String, dynamic> m) => m['type']).toList()}',
  );
}

Future<(WebSocket, List<Map<String, dynamic>>)> _connectDevice(
  PcHubServer server,
  String token,
  String deviceId,
  String deviceName,
) async {
  final WebSocket socket = await WebSocket.connect(
    'ws://127.0.0.1:${server.port}${SyncProtocol.websocketPath}?token=$token',
  );
  final List<Map<String, dynamic>> messages = <Map<String, dynamic>>[];
  socket.listen((dynamic data) {
    if (data is! String) return;
    final dynamic decoded = jsonDecode(data);
    if (decoded is Map) {
      messages.add(Map<String, dynamic>.from(decoded));
    }
  });
  socket.add(
    jsonEncode(<String, dynamic>{
      'type': SyncProtocol.msgHello,
      'deviceId': deviceId,
      'deviceName': deviceName,
      'platform': 'android',
      'appVersion': '0.2.0',
    }),
  );
  await _waitForMessage(messages, SyncProtocol.msgHelloAck);
  messages.clear();
  return (socket, messages);
}

void main() {
  test('shutdown 停止服务且可重复调用', () async {
    final PcHubServer server = _newServer();
    await server.start();
    expect(server.running, isTrue);

    await server.shutdown();
    expect(server.running, isFalse);

    // 锁定后主页 dispose 可能再次调用，必须幂等。
    await server.stop();
    await server.shutdown();
    expect(server.running, isFalse);
  });

  test('health 公开且返回 serverId/name，changes 需要设备 token', () async {
    final PcHubServer server = _newServer();
    await server.start();
    addTearDown(() async => server.stop());
    final HttpClient client = HttpClient();
    addTearDown(client.close);

    final String base = 'http://127.0.0.1:${server.port}';
    final (int healthStatus, String healthBody) = await _send(
      client,
      'GET',
      '$base${SyncProtocol.healthPath}',
    );
    expect(healthStatus, HttpStatus.ok);
    final Map<String, dynamic> health =
        jsonDecode(healthBody) as Map<String, dynamic>;
    expect(health['protocol'], SyncProtocol.version);
    expect(health['status'], 'ok');
    expect(health['serverId'], server.serverId);
    expect(health['serverName'], isNotEmpty);

    final (int noAuthStatus, String _) = await _send(
      client,
      'GET',
      '$base${SyncProtocol.changesPath}',
    );
    expect(noAuthStatus, HttpStatus.unauthorized);
  });

  test('配对需要 deviceId；成功后拿 per-device token；重新配对作废旧 token', () async {
    final PcHubServer server = _newServer();
    await server.start();
    addTearDown(() async => server.stop());
    final HttpClient client = HttpClient();
    addTearDown(client.close);
    final String base = 'http://127.0.0.1:${server.port}';
    final String deviceId = generateDeviceUuidV4();

    final (int missingIdStatus, String missingIdBody) = await _send(
      client,
      'POST',
      '$base${SyncProtocol.pairPath}',
      body: <String, dynamic>{'pairingCode': _pairingCode},
    );
    expect(missingIdStatus, HttpStatus.badRequest);
    expect(
      (jsonDecode(missingIdBody) as Map<String, dynamic>)['error'],
      'device_id_required',
    );

    final String firstToken = await _pairDevice(
      client,
      base,
      deviceId: deviceId,
    );
    expect(firstToken, matches(RegExp(r'^[0-9a-f]{64}$')));

    final String secondToken = await _pairDevice(
      client,
      base,
      deviceId: deviceId,
    );
    expect(secondToken, isNot(firstToken));

    final (int oldTokenStatus, String _) = await _send(
      client,
      'GET',
      '$base${SyncProtocol.changesPath}',
      token: firstToken,
    );
    expect(oldTokenStatus, HttpStatus.unauthorized);

    final CustomerContact contact = _contact();
    final (int pushStatus, String pushBody) = await _send(
      client,
      'POST',
      '$base${SyncProtocol.pushPath}',
      token: secondToken,
      body: <String, dynamic>{
        'records': <Map<String, dynamic>>[contact.toJson()],
      },
    );
    expect(pushStatus, HttpStatus.ok);
    final Map<String, dynamic> pushed =
        jsonDecode(pushBody) as Map<String, dynamic>;
    expect((pushed['saved'] as List<dynamic>).length, 1);

    final (int changesStatus, String changesBody) = await _send(
      client,
      'GET',
      '$base${SyncProtocol.changesPath}?since=2026-12-09T09:00:00.000Z',
      token: secondToken,
    );
    expect(changesStatus, HttpStatus.ok);
    final Map<String, dynamic> changes =
        jsonDecode(changesBody) as Map<String, dynamic>;
    expect((changes['records'] as List<dynamic>).length, 1);
  });

  test('WebSocket 鉴权连接并响应 ping；hello deviceId 不匹配关闭 4003', () async {
    final PcHubServer server = _newServer();
    await server.start();
    addTearDown(() async => server.stop());
    final HttpClient client = HttpClient();
    addTearDown(client.close);
    final String base = 'http://127.0.0.1:${server.port}';
    final String deviceId = generateDeviceUuidV4();
    final String token = await _pairDevice(client, base, deviceId: deviceId);

    final WebSocket socket = await WebSocket.connect(
      'ws://127.0.0.1:${server.port}${SyncProtocol.websocketPath}?token=$token',
    );
    addTearDown(() async => socket.close());
    socket.add(jsonEncode(<String, dynamic>{'type': 'ping'}));
    final dynamic reply = await socket.first.timeout(
      const Duration(seconds: 2),
    );
    expect(reply, isA<String>());
    final Map<String, dynamic> message =
        jsonDecode(reply as String) as Map<String, dynamic>;
    expect(message['type'], 'pong');

    final WebSocket mismatch = await WebSocket.connect(
      'ws://127.0.0.1:${server.port}${SyncProtocol.websocketPath}?token=$token',
    );
    addTearDown(() async => mismatch.close());
    mismatch.add(
      jsonEncode(<String, dynamic>{
        'type': SyncProtocol.msgHello,
        'deviceId': generateDeviceUuidV4(),
        'deviceName': '另一台手机',
      }),
    );
    await mismatch.drain<void>().timeout(const Duration(seconds: 2));
    expect(mismatch.closeCode, 4003);
  });

  test('首次连接授权：同意后信任，拒绝返回 403', () async {
    final PcHubServer approvedServer = PcHubServer(
      port: 0,
      pairingCode: _pairingCode,
    );
    approvedServer.onAuthorizationRequest =
        (PcHubAuthorizationRequest request) async {
          expect(request.deviceName, '待授权手机');
          return true;
        };
    await approvedServer.start();
    addTearDown(() async => approvedServer.stop());
    final HttpClient approvedClient = HttpClient();
    addTearDown(approvedClient.close);
    final String approvedBase = 'http://127.0.0.1:${approvedServer.port}';
    final String approvedId = generateDeviceUuidV4();
    await _pairDevice(
      approvedClient,
      approvedBase,
      deviceId: approvedId,
      deviceName: '待授权手机',
    );
    expect(approvedServer.deviceRegistry.isTrusted(approvedId), isTrue);

    final PcHubServer rejectedServer = PcHubServer(
      port: 0,
      pairingCode: _pairingCode,
    );
    rejectedServer.onAuthorizationRequest = (_) async => false;
    await rejectedServer.start();
    addTearDown(() async => rejectedServer.stop());
    final HttpClient rejectedClient = HttpClient();
    addTearDown(rejectedClient.close);
    final String rejectedBase = 'http://127.0.0.1:${rejectedServer.port}';
    final (int status, String body) = await _send(
      rejectedClient,
      'POST',
      '$rejectedBase${SyncProtocol.pairPath}',
      body: <String, dynamic>{
        'pairingCode': _pairingCode,
        'deviceId': generateDeviceUuidV4(),
        'deviceName': '拒绝手机',
      },
    );
    expect(status, HttpStatus.forbidden);
    expect(
      (jsonDecode(body) as Map<String, dynamic>)['error'],
      'device_rejected',
    );
  });

  test('拉黑后：pair 403、旧 token 立即失效', () async {
    final PcHubServer server = _newServer();
    await server.start();
    addTearDown(() async => server.stop());
    final HttpClient client = HttpClient();
    addTearDown(client.close);
    final String base = 'http://127.0.0.1:${server.port}';
    final String deviceId = generateDeviceUuidV4();
    final String token = await _pairDevice(client, base, deviceId: deviceId);

    await server.addToBlacklist(deviceId);

    final (int pairStatus, String pairBody) = await _send(
      client,
      'POST',
      '$base${SyncProtocol.pairPath}',
      body: <String, dynamic>{
        'pairingCode': _pairingCode,
        'deviceId': deviceId,
        'deviceName': '测试手机',
      },
    );
    expect(pairStatus, HttpStatus.forbidden);
    expect(
      (jsonDecode(pairBody) as Map<String, dynamic>)['error'],
      'device_blacklisted',
    );

    final (int changesStatus, String _) = await _send(
      client,
      'GET',
      '$base${SyncProtocol.changesPath}',
      token: token,
    );
    expect(changesStatus, HttpStatus.unauthorized);
  });

  test('删除后进回收站，恢复清删除标记并提升版本', () async {
    final PcHubServer server = _newServer();
    addTearDown(server.stop);

    await server.upsertMany(<CustomerContact>[
      _contact(uid: 'u1'),
      _contact(uid: 'u2', name: '李四'),
    ]);
    expect(server.records.length, 2);
    expect(server.deletedRecords, isEmpty);

    await server.delete('u1');
    expect(server.records.length, 1);
    final List<CustomerContact> trash = server.deletedRecords;
    expect(trash.length, 1);
    expect(trash.single.uid, 'u1');
    expect(trash.single.deletedAt, isNotNull);

    await server.restore('u1');
    expect(server.deletedRecords, isEmpty);
    final CustomerContact restored = server.records.firstWhere(
      (CustomerContact contact) => contact.uid == 'u1',
    );
    expect(restored.deletedAt, isNull);
    expect(restored.phone, '13800138000');
    expect(restored.version, 3);
  });

  test('恢复未删除或不存在的记录不改变版本', () async {
    final PcHubServer server = _newServer();
    addTearDown(server.stop);

    await server.upsertMany(<CustomerContact>[_contact(uid: 'u1')]);
    await server.restore('u1');
    await server.restore('missing');
    expect(server.records.single.version, 1);
    expect(server.records.single.deletedAt, isNull);
    expect(server.recordCount, 1);
  });

  test('GET /changes 下发 phone3 / records3（同步契约完整）', () async {
    final PcHubServer server = _newServer();
    await server.start();
    addTearDown(() async => server.stop());
    final HttpClient client = HttpClient();
    addTearDown(client.close);
    final String base = 'http://127.0.0.1:${server.port}';
    final String token = await _pairDevice(client, base);

    await server.upsertMany(<CustomerContact>[
      _contact(uid: 'u_pc').copyWith(
        note: <String, dynamic>{
          'uid': 'u_pc',
          'phone3': '13700000000',
          'records3': <Map<String, dynamic>>[
            <String, dynamic>{'at': '2026-12-08T10:00:00.000', 'text': 'PC 专属'},
          ],
        },
      ),
    ]);
    expect(server.recordOf('u_pc')!.note['phone3'], '13700000000');

    final (int status, String body) = await _send(
      client,
      'GET',
      '$base${SyncProtocol.changesPath}',
      token: token,
    );
    expect(status, HttpStatus.ok);
    expect(body.contains('phone3'), isTrue);
    expect(body.contains('records3'), isTrue);
  });

  test('手机推送同 uid 不清空 PC 专属 phone3 / records3，并返回 ACK', () async {
    final PcHubServer server = _newServer();
    await server.start();
    addTearDown(() async => server.stop());
    final HttpClient client = HttpClient();
    addTearDown(client.close);
    final String base = 'http://127.0.0.1:${server.port}';
    final String token = await _pairDevice(client, base);

    await server.upsertMany(<CustomerContact>[
      _contact(uid: 'u_pc').copyWith(
        note: <String, dynamic>{
          'uid': 'u_pc',
          'phone3': '13700000000',
          'records3': <Map<String, dynamic>>[
            <String, dynamic>{'at': '2026-12-08T10:00:00.000', 'text': 'PC 专属'},
          ],
        },
      ),
    ]);

    final CustomerContact fromPhone = CustomerContact(
      uid: 'u_pc',
      name: '张三',
      phone: '13800138000',
      tag: '客户',
      rating: 1,
      createdAt: DateTime.utc(2026, 12, 1, 9),
      note: <String, dynamic>{'uid': 'u_pc'},
      version: 5,
      updatedAt: DateTime.utc(2026, 12, 10, 10),
    );
    final (int status, String responseBody) = await _send(
      client,
      'POST',
      '$base${SyncProtocol.pushPath}',
      token: token,
      body: <String, dynamic>{
        'records': <Map<String, dynamic>>[fromPhone.toJson()],
      },
    );
    expect(status, HttpStatus.ok);
    final SyncAck ack = SyncAck.fromJson(
      jsonDecode(responseBody) as Map<String, dynamic>,
    );
    expect(ack.isAcked(SyncProtocol.entityContact, 'u_pc'), isTrue);
    expect(ack.updated, 1);

    final CustomerContact stored = server.recordOf('u_pc')!;
    expect(stored.version, 5);
    expect(stored.note['phone3'], '13700000000');
    expect(stored.note['records3'], isNotNull);
    expect(stored.sourceDeviceId, isNotNull);
  });

  test('手机推送携带不同跟进记录时，PC 跟进以本地为准不被覆盖', () async {
    final PcHubServer server = _newServer();
    await server.start();
    addTearDown(() async => server.stop());
    final HttpClient client = HttpClient();
    addTearDown(client.close);
    final String base = 'http://127.0.0.1:${server.port}';
    final String token = await _pairDevice(client, base);

    await server.upsertMany(<CustomerContact>[
      _contact(uid: 'u_follow').copyWith(
        note: <String, dynamic>{
          'uid': 'u_follow',
          'records': <Map<String, dynamic>>[
            <String, dynamic>{
              'at': '2026-12-08T10:00:00.000',
              'text': 'PC 端跟进',
            },
          ],
        },
      ),
    ]);

    final CustomerContact fromPhone = CustomerContact(
      uid: 'u_follow',
      name: '张三',
      phone: '13800138000',
      tag: '客户',
      rating: 1,
      createdAt: DateTime.utc(2026, 12, 1, 9),
      note: <String, dynamic>{
        'uid': 'u_follow',
        'records': <Map<String, dynamic>>[
          <String, dynamic>{'at': '2020-01-01T00:00:00.000', 'text': '手机端旧跟进'},
        ],
      },
      version: 9,
      updatedAt: DateTime.utc(2026, 12, 12, 10),
    );
    final (int status, String responseBody) = await _send(
      client,
      'POST',
      '$base${SyncProtocol.pushPath}',
      token: token,
      body: <String, dynamic>{
        'records': <Map<String, dynamic>>[fromPhone.toJson()],
      },
    );
    expect(status, HttpStatus.ok, reason: responseBody);

    final CustomerContact stored = server.recordOf('u_follow')!;
    final List<dynamic> records = stored.note['records'] as List<dynamic>;
    expect((records.single as Map<String, dynamic>)['text'], 'PC 端跟进');
  });

  test('定向发送只到达目标设备，并回传 dial_ack/control', () async {
    final PcHubServer server = _newServer();
    await server.start();
    addTearDown(() async => server.stop());
    final HttpClient client = HttpClient();
    addTearDown(client.close);
    final String base = 'http://127.0.0.1:${server.port}';
    final String deviceA = generateDeviceUuidV4();
    final String deviceB = generateDeviceUuidV4();
    final String tokenA = await _pairDevice(
      client,
      base,
      deviceId: deviceA,
      deviceName: '手机 A',
    );
    final String tokenB = await _pairDevice(
      client,
      base,
      deviceId: deviceB,
      deviceName: '手机 B',
    );
    final (WebSocket socketA, List<Map<String, dynamic>> messagesA) =
        await _connectDevice(server, tokenA, deviceA, '手机 A');
    final (WebSocket socketB, List<Map<String, dynamic>> messagesB) =
        await _connectDevice(server, tokenB, deviceB, '手机 B');
    addTearDown(() async {
      await socketA.close();
      await socketB.close();
    });

    final DialTask task = DialTask(
      taskId: 'task-a',
      batchName: '定向批次',
      items: const <DialTaskItem>[
        DialTaskItem(uid: 'u1', phone: '13800138000', name: '张三'),
      ],
    );
    expect(server.sendDialTaskTo(<String>[deviceA], task), isTrue);
    final Map<String, dynamic> dialTask = await _waitForMessage(
      messagesA,
      SyncProtocol.msgDialTask,
    );
    expect(dialTask['taskId'], 'task-a');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(
      messagesB.where(
        (Map<String, dynamic> m) => m['type'] == SyncProtocol.msgDialTask,
      ),
      isEmpty,
    );
    expect(server.sendDialTaskTo(<String>['missing-device'], task), isFalse);

    expect(
      server.sendControlTo(<String>[
        deviceB,
      ], const DialControl(taskId: 'task-a', action: 'pause')),
      isTrue,
    );
    final Map<String, dynamic> control = await _waitForMessage(
      messagesB,
      SyncProtocol.msgDialControl,
    );
    expect(control['action'], 'pause');
    expect(
      messagesA.where(
        (Map<String, dynamic> m) => m['type'] == SyncProtocol.msgDialControl,
      ),
      isEmpty,
    );

    final Completer<(String, String, bool, String, String)> ack =
        Completer<(String, String, bool, String, String)>();
    server.onDialAck =
        (
          String deviceId,
          String taskId,
          bool accepted,
          String reason,
          String code,
        ) {
          if (!ack.isCompleted) {
            ack.complete((deviceId, taskId, accepted, reason, code));
          }
        };
    socketA.add(
      jsonEncode(<String, dynamic>{
        'type': SyncProtocol.msgDialAck,
        'taskId': 'task-a',
        'accepted': false,
        'reason': '没有拨号权限',
        'code': 'FOREGROUND_REQUIRED',
      }),
    );
    final (
      String ackDevice,
      String ackTask,
      bool accepted,
      String reason,
      String code,
    ) = await ack.future.timeout(
      const Duration(seconds: 2),
    );
    expect(ackDevice, deviceA);
    expect(ackTask, 'task-a');
    expect(accepted, isFalse);
    expect(reason, '没有拨号权限');
    expect(code, 'FOREGROUND_REQUIRED');
    final PcDeviceSession session = server.devices.firstWhere(
      (PcDeviceSession item) => item.deviceId == deviceA,
    );
    expect(session.lastDialAccepted, isFalse);
    expect(session.lastDialReason, '没有拨号权限');
  });
  test('records 缓存：重复读取复用同一列表，写入后版本递增', () async {
    final PcHubServer server = _newServer();
    final List<CustomerContact> first = server.records;
    final List<CustomerContact> second = server.records;
    expect(identical(first, second), isTrue);
    expect(server.recordsRevision, 0);

    await server.upsert(_contact(uid: 'cache-1', name: '缓存客户'));
    expect(server.recordsRevision, greaterThan(0));
    final List<CustomerContact> after = server.records;
    expect(after, isNot(same(first)));
    expect(after.single.uid, 'cache-1');

    await server.delete('cache-1');
    expect(server.records, isEmpty);
    expect(server.recordsRevision, greaterThan(1));
  });

  test('远程擦除在线下发，回执后完成并撤销 token', () async {
    final PcHubServer server = _newServer();
    await server.start();
    addTearDown(() async => server.stop());
    final HttpClient client = HttpClient();
    addTearDown(client.close);
    final String base = 'http://127.0.0.1:${server.port}';
    final String deviceId = generateDeviceUuidV4();
    final String token = await _pairDevice(
      client,
      base,
      deviceId: deviceId,
      deviceName: '待擦除手机',
    );
    final (WebSocket socket, List<Map<String, dynamic>> messages) =
        await _connectDevice(server, token, deviceId, '待擦除手机');
    addTearDown(socket.close);

    final PcRemoteWipeDispatchResult result = await server.requestRemoteWipe(
      deviceId,
    );
    expect(result.found, isTrue);
    expect(result.sent, isTrue);
    expect(result.pending, isFalse);

    final Map<String, dynamic> wipe = await _waitForMessage(
      messages,
      SyncProtocol.msgWipeRequest,
    );
    expect(wipe['wipeId'], result.wipeId);
    expect(wipe['pullFirst'], isFalse);

    socket.add(
      jsonEncode(<String, dynamic>{
        'type': SyncProtocol.msgWipeAck,
        'wipeId': result.wipeId,
        'ok': true,
        'pulled': 0,
      }),
    );

    final DateTime deadline = DateTime.now().add(const Duration(seconds: 2));
    PcDeviceRecord? record = server.deviceRegistry.byDeviceId(deviceId);
    while (DateTime.now().isBefore(deadline) &&
        record?.wipeStatus != PcDeviceWipeStatus.completed) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      record = server.deviceRegistry.byDeviceId(deviceId);
    }
    expect(record?.wipeStatus, PcDeviceWipeStatus.completed);
    expect(record?.lastWipedAt, isNotNull);
    expect(record?.isTrusted, isFalse);

    final (int status, String _) = await _send(
      client,
      'GET',
      '$base${SyncProtocol.changesPath}',
      token: token,
    );
    expect(status, HttpStatus.unauthorized);
  });

  test('远程擦除离线记录待执行，下次 hello 优先补发', () async {
    final PcHubServer server = _newServer();
    await server.start();
    addTearDown(() async => server.stop());
    final HttpClient client = HttpClient();
    addTearDown(client.close);
    final String base = 'http://127.0.0.1:${server.port}';
    final String deviceId = generateDeviceUuidV4();
    final String token = await _pairDevice(
      client,
      base,
      deviceId: deviceId,
      deviceName: '离线手机',
    );

    final PcRemoteWipeDispatchResult result = await server.requestRemoteWipe(
      deviceId,
    );
    expect(result.found, isTrue);
    expect(result.sent, isFalse);
    expect(result.pending, isTrue);
    expect(
      server.deviceRegistry.byDeviceId(deviceId)!.wipeStatus,
      PcDeviceWipeStatus.pending,
    );

    final WebSocket socket = await WebSocket.connect(
      'ws://127.0.0.1:${server.port}${SyncProtocol.websocketPath}?token=$token',
    );
    addTearDown(socket.close);
    final List<Map<String, dynamic>> messages = <Map<String, dynamic>>[];
    socket.listen((dynamic data) {
      if (data is! String) return;
      final dynamic decoded = jsonDecode(data);
      if (decoded is Map) {
        messages.add(Map<String, dynamic>.from(decoded));
      }
    });
    socket.add(
      jsonEncode(<String, dynamic>{
        'type': SyncProtocol.msgHello,
        'deviceId': deviceId,
        'deviceName': '离线手机',
        'platform': 'android',
        'appVersion': '0.2.0',
      }),
    );
    await _waitForMessage(messages, SyncProtocol.msgHelloAck);
    final Map<String, dynamic> wipe = await _waitForMessage(
      messages,
      SyncProtocol.msgWipeRequest,
    );
    expect(wipe['wipeId'], result.wipeId);
    expect(
      server.deviceRegistry.byDeviceId(deviceId)!.wipeStatus,
      PcDeviceWipeStatus.dispatched,
    );
  });
}
