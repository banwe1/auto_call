import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/phone_client.dart';

CustomerContact _contact({
  required String uid,
  required String name,
  required int version,
  required DateTime updatedAt,
  String phone = '13800138000',
}) {
  return CustomerContact(
    uid: uid,
    name: name,
    phone: phone,
    tag: '客户',
    rating: 1,
    createdAt: DateTime.utc(2026, 1, 1),
    note: <String, dynamic>{'uid': uid, 'type': 'A'},
    version: version,
    updatedAt: updatedAt,
  );
}

const String pairingCode = '246824';

void main() {
  late PcHubServer server;
  late PhoneClient phone;

  setUp(() async {
    server = PcHubServer(
      port: 0,
      pairingCode: pairingCode,
      autoApprovePairing: true,
    );
    await server.start();
    phone = PhoneClient(baseUrl: 'http://127.0.0.1:${server.port}');
  });

  tearDown(() async {
    phone.close();
    await server.stop();
  });

  test('health 公开，未配对与错配对码被拒，配对后拿到 token', () async {
    final (int healthStatus, Map<String, dynamic> health) = await phone
        .health();
    expect(healthStatus, HttpStatus.ok);
    expect(health['status'], 'ok');
    expect(health['pairingRequired'], isTrue);
    expect(health['protocol'], SyncProtocol.version);
    expect(health['port'], server.port);

    final (int deniedStatus, _) = await phone.pull();
    expect(deniedStatus, HttpStatus.unauthorized);

    final (int wrongStatus, Map<String, dynamic> wrong) = await phone.pair(
      '000000',
    );
    expect(wrongStatus, HttpStatus.unauthorized);
    expect(wrong['error'], 'invalid_pairing_code');
    expect(phone.token, isNull);

    final (int pairStatus, Map<String, dynamic> paired) = await phone.pair(
      pairingCode,
    );
    expect(pairStatus, HttpStatus.ok);
    expect(phone.token, isNotNull);
    expect(phone.token, paired['token']);
    expect(paired['port'], server.port);

    final (int okStatus, Map<String, dynamic> changes) = await phone.pull();
    expect(okStatus, HttpStatus.ok);
    expect(recordsOf(changes), isEmpty);

    await expectLater(
      WebSocket.connect(
        '${phone.baseUrl.replaceFirst('http://', 'ws://')}'
        '${SyncProtocol.websocketPath}',
      ),
      throwsA(isA<WebSocketException>()),
    );
  });

  test('增量拉取与双向合并：时间新者胜，过期推送被 PC 回写', () async {
    await phone.pair(pairingCode);

    await server.upsertMany(<CustomerContact>[
      _contact(
        uid: 'u1',
        name: '张三',
        version: 1,
        updatedAt: DateTime.utc(2026, 2, 1),
      ),
    ]);
    final (_, Map<String, dynamic> firstPull) = await phone.pull();
    final CustomerContact phoneCopy = recordsOf(firstPull).single;
    expect(phoneCopy.uid, 'u1');
    expect(phoneCopy.version, 1);

    // PC 端改成 v2（时间更新），手机端按 since 增量拉到
    await server.upsertMany(<CustomerContact>[
      _contact(
        uid: 'u1',
        name: '张三改',
        version: 2,
        updatedAt: DateTime.utc(2026, 2, 5),
      ),
    ]);
    final (_, Map<String, dynamic> incremental) = await phone.pull(
      since: DateTime.utc(2026, 2, 1),
    );
    final List<CustomerContact> remote = recordsOf(incremental);
    expect(remote.single.name, '张三改');

    final CustomerMergeResult moveToPhone = CustomerSyncEngine.merge(
      local: <CustomerContact>[phoneCopy],
      remote: remote,
    );
    expect(moveToPhone.toSave.single.name, '张三改');
    expect(moveToPhone.toPush, isEmpty);
    expect(moveToPhone.remoteNewer, 1);

    // 手机端改得更晚（v3 / 02-09）-> 推给 PC，PC 接受
    final (int pushStatus, Map<String, dynamic> accepted) = await phone.push(
      <CustomerContact>[
        _contact(
          uid: 'u1',
          name: '手机改名',
          version: 3,
          updatedAt: DateTime.utc(2026, 2, 9),
        ),
      ],
    );
    expect(pushStatus, HttpStatus.ok);
    expect(recordsOf(accepted, 'saved').single.name, '手机改名');
    expect(accepted['toPush'], isEmpty);
    expect(
      server.records.firstWhere((CustomerContact c) => c.uid == 'u1').version,
      3,
    );

    // 手机推来时间更旧但版本更高的记录 -> PC 判本地胜，返回 toPush 让手机回写
    await server.upsertMany(<CustomerContact>[
      _contact(
        uid: 'u2',
        name: '李四',
        version: 1,
        updatedAt: DateTime.utc(2026, 2, 10),
      ),
    ]);
    final (_, Map<String, dynamic> rejected) = await phone.push(
      <CustomerContact>[
        _contact(
          uid: 'u2',
          name: '李四手机版',
          version: 9,
          updatedAt: DateTime.utc(2026, 2, 8),
        ),
      ],
    );
    expect(recordsOf(rejected, 'saved'), isEmpty);
    final List<CustomerContact> handedBack = recordsOf(rejected, 'toPush');
    final CustomerContact keptByPc = handedBack.firstWhere(
      (CustomerContact c) => c.uid == 'u2',
    );
    expect(keptByPc.name, '李四');
    expect(keptByPc.version, 1);
    expect(rejected['localNewer'], greaterThanOrEqualTo(1));
    // 引擎把 PC 独有的记录（u1）也一并放回 toPush，手机端据此补齐。
    expect(handedBack.any((CustomerContact c) => c.uid == 'u1'), isTrue);
    expect(
      server.records.firstWhere((CustomerContact c) => c.uid == 'u2').name,
      '李四',
    );
  });

  test('重复 push 幂等：记录数不增长，返回 ACK 供手机清队列', () async {
    await phone.pair(pairingCode);
    final CustomerContact repeated = _contact(
      uid: 'dup',
      name: '重复推送',
      version: 1,
      updatedAt: DateTime.utc(2026, 4, 1),
    );

    final (int firstStatus, Map<String, dynamic> first) = await phone.push(
      <CustomerContact>[repeated],
    );
    expect(firstStatus, HttpStatus.ok);
    final SyncAck firstAck = SyncAck.fromJson(first);
    expect(firstAck.inserted, 1);
    expect(firstAck.isAcked(SyncProtocol.entityContact, 'dup'), isTrue);
    expect(server.recordCount, 1);

    final (int secondStatus, Map<String, dynamic> second) = await phone.push(
      <CustomerContact>[repeated],
    );
    expect(secondStatus, HttpStatus.ok);
    final SyncAck secondAck = SyncAck.fromJson(second);
    expect(secondAck.inserted, 0);
    expect(secondAck.updated, 0);
    expect(secondAck.unchanged, 1);
    expect(secondAck.isAcked(SyncProtocol.entityContact, 'dup'), isTrue);
    expect(server.recordCount, 1);
  });

  test('同一请求内重复 recordId 只落一条，保留 updatedAt 最新', () async {
    await phone.pair(pairingCode);

    final (_, Map<String, dynamic> response) = await phone.push(
      <CustomerContact>[
        _contact(
          uid: 'dup2',
          name: '旧版本',
          version: 1,
          updatedAt: DateTime.utc(2026, 4, 1),
        ),
        _contact(
          uid: 'dup2',
          name: '新版本',
          version: 2,
          updatedAt: DateTime.utc(2026, 4, 3),
        ),
        _contact(
          uid: 'dup2',
          name: '更旧版本',
          version: 1,
          updatedAt: DateTime.utc(2026, 3, 30),
        ),
      ],
    );

    final SyncAck ack = SyncAck.fromJson(response);
    expect(ack.ackedCount, 1);
    expect(server.recordCount, 1);
    expect(server.records.single.name, '新版本');
    expect(server.records.single.version, 2);
  });

  test('拉取游标使用 PC serverTime，不依赖手机时钟', () async {
    await phone.pair(pairingCode);
    await server.upsertMany(<CustomerContact>[
      _contact(
        uid: 'cursor',
        name: '第一版',
        version: 1,
        updatedAt: DateTime.utc(2026, 5, 1),
      ),
    ]);
    final (_, Map<String, dynamic> firstPull) = await phone.pull();
    final String cursor = firstPull['serverTime'] as String;
    expect(DateTime.tryParse(cursor), isNotNull);

    await server.upsertMany(<CustomerContact>[
      _contact(
        uid: 'cursor',
        name: '第二版',
        version: 2,
        updatedAt: DateTime.utc(2026, 5, 2),
      ),
    ]);
    final (_, Map<String, dynamic> incremental) = await phone.pull(
      since: DateTime.parse(cursor),
    );
    expect(
      recordsOf(incremental)
          .firstWhere((CustomerContact contact) => contact.uid == 'cursor')
          .name,
      '第二版',
    );
  });

  test('删除与恢复沿 WebSocket 与增量通道传播', () async {
    await phone.pair(pairingCode);

    final WebSocket socket = await phone.openSocket();
    final StreamIterator<dynamic> messages = StreamIterator<dynamic>(socket);
    addTearDown(() async {
      await messages.cancel();
      await socket.close();
    });

    Future<Map<String, dynamic>> nextMessage() async {
      expect(
        await messages.moveNext().timeout(const Duration(seconds: 3)),
        isTrue,
      );
      return jsonDecode(messages.current as String) as Map<String, dynamic>;
    }

    // 先跑一次 ping/pong 确认服务端已登记该连接，避免连接刚建立的注册竞态。
    socket.add(jsonEncode(<String, dynamic>{'type': 'ping'}));
    final Map<String, dynamic> pong = await nextMessage();
    expect(pong['type'], 'pong');

    await server.upsertMany(<CustomerContact>[
      _contact(
        uid: 'u3',
        name: '王五',
        version: 1,
        updatedAt: DateTime.utc(2026, 3, 1),
      ),
    ]);
    final Map<String, dynamic> created = await nextMessage();
    expect(created['type'], 'changes');
    expect(recordsOf(created).single.uid, 'u3');

    await server.delete('u3');
    final Map<String, dynamic> deleted = await nextMessage();
    final CustomerContact tombstone = recordsOf(deleted).single;
    expect(tombstone.uid, 'u3');
    expect(tombstone.deleted, isTrue);
    expect(server.records, isEmpty);

    final (_, Map<String, dynamic> afterDelete) = await phone.pull(
      since: DateTime.utc(2026, 3, 2),
    );
    expect(
      recordsOf(afterDelete).any(
        (CustomerContact contact) => contact.uid == 'u3' && contact.deleted,
      ),
      isTrue,
    );

    await server.restore('u3');
    final Map<String, dynamic> restored = await nextMessage();
    final CustomerContact revived = recordsOf(restored).single;
    expect(revived.uid, 'u3');
    expect(revived.deleted, isFalse);
    expect(revived.version, greaterThan(tombstone.version));

    final (_, Map<String, dynamic> fullPull) = await phone.pull();
    expect(recordsOf(fullPull).single.deleted, isFalse);
    expect(server.records.single.uid, 'u3');
  });

  test('强制同步：PC 发 sync_request，手机回执后清除等待并回调', () async {
    await phone.pair(pairingCode);

    final List<PcRecordsReceived> received = <PcRecordsReceived>[];
    server.onRecordsReceived = received.add;
    final List<(String, bool, int, int)> acks = <(String, bool, int, int)>[];
    server.onSyncRequestAck = (
      String deviceId,
      bool ok,
      int pushed,
      int pulled,
    ) => acks.add((deviceId, ok, pushed, pulled));

    final WebSocket socket = await phone.openSocket();
    final StreamIterator<dynamic> messages = StreamIterator<dynamic>(socket);
    addTearDown(() async {
      await messages.cancel();
      await socket.close();
    });

    Future<Map<String, dynamic>> nextMessage({
      Duration timeout = const Duration(seconds: 5),
    }) async {
      final bool hasNext = await messages.moveNext().timeout(timeout);
      expect(hasNext, isTrue, reason: '等待 WebSocket 消息超时');
      return jsonDecode(messages.current as String) as Map<String, dynamic>;
    }

    Future<Map<String, dynamic>> nextOfType(String type) async {
      final Map<String, dynamic> message = await nextMessage();
      expect(message['type'], type);
      return message;
    }

    // 先用 ping/pong 确认服务端已登记该连接。
    socket.add(jsonEncode(<String, dynamic>{'type': 'ping'}));
    await nextOfType('pong');

    socket.add(
      jsonEncode(<String, dynamic>{
        'type': SyncProtocol.msgHello,
        'deviceId': phone.deviceId,
        'deviceName': '测试手机',
        'platform': 'test',
      }),
    );
    final Map<String, dynamic> hello = await nextMessage();
    expect(hello['type'], SyncProtocol.msgHelloAck);
    expect(hello['trusted'], isTrue);
    expect(hello['serverId'], server.serverId);

    expect(server.isDeviceOnline(phone.deviceId), isTrue);
    expect(server.requestDeviceSync(phone.deviceId), isTrue);
    expect(server.isSyncRequestPending(phone.deviceId), isTrue);

    final Map<String, dynamic> request = await nextOfType(
      SyncProtocol.msgSyncRequest,
    );
    final String requestId = '${request['requestId']}';
    expect(requestId, isNotEmpty);
    expect(request['reason'], 'manual');

    // 手机按请求执行一次 Push，然后回执实际条数。
    final (int pushStatus, _) = await phone.push(<CustomerContact>[
      _contact(
        uid: 'forced',
        name: '强制同步',
        version: 1,
        updatedAt: DateTime.utc(2026, 6, 1),
      ),
    ]);
    expect(pushStatus, HttpStatus.ok);
    expect(server.recordCount, 1);
    expect(received.single.totalChanged, 1);
    expect(received.single.deviceId, phone.deviceId);
    expect(server.lastRecordsReceivedAt, isNotNull);

    socket.add(
      jsonEncode(<String, dynamic>{
        'type': SyncProtocol.msgSyncRequestAck,
        'requestId': requestId,
        'ok': true,
        'pushed': 1,
        'pulled': 0,
      }),
    );

    final DateTime deadline = DateTime.now().add(const Duration(seconds: 5));
    while (server.isSyncRequestPending(phone.deviceId) &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(server.isSyncRequestPending(phone.deviceId), isFalse);
    expect(acks.single.$1, phone.deviceId);
    expect(acks.single.$2, isTrue);
    expect(acks.single.$3, 1);
    expect(acks.single.$4, 0);

    // 重复推送同一条不产生新记录，也不再触发接收提示。
    await phone.push(<CustomerContact>[
      _contact(
        uid: 'forced',
        name: '强制同步',
        version: 1,
        updatedAt: DateTime.utc(2026, 6, 1),
      ),
    ]);
    expect(server.recordCount, 1);
    expect(received.length, 1);
  });
}
