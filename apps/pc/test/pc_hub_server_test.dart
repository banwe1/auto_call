import 'dart:convert';
import 'dart:io';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:flutter_test/flutter_test.dart';

/// 本地回环测试用的固定占位 token（非真实凭证，仅用于鉴权路径断言）。
const String _testToken = 'test-token'; // security-ignore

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

void main() {
  test('health 公开，changes 需要 token', () async {
    final PcHubServer server = PcHubServer(
      port: 0,
      token: _testToken,
      pairingCode: '1234',
    );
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

    final (int noAuthStatus, String _) = await _send(
      client,
      'GET',
      '$base${SyncProtocol.changesPath}',
    );
    expect(noAuthStatus, HttpStatus.unauthorized);
  });

  test('配对码换 token，推送后可按 since 拉取', () async {
    final PcHubServer server = PcHubServer(
      port: 0,
      token: _testToken,
      pairingCode: '1234',
    );
    await server.start();
    addTearDown(() async => server.stop());
    final HttpClient client = HttpClient();
    addTearDown(client.close);
    final String base = 'http://127.0.0.1:${server.port}';

    final (int pairStatus, String pairBody) = await _send(
      client,
      'POST',
      '$base${SyncProtocol.pairPath}',
      body: <String, dynamic>{'pairingCode': '1234'},
    );
    expect(pairStatus, HttpStatus.ok);
    final Map<String, dynamic> paired =
        jsonDecode(pairBody) as Map<String, dynamic>;
    expect(paired['token'], _testToken);

    final CustomerContact contact = _contact();
    final (int pushStatus, String pushBody) = await _send(
      client,
      'POST',
      '$base${SyncProtocol.pushPath}',
      token: _testToken,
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
      token: _testToken,
    );
    expect(changesStatus, HttpStatus.ok);
    final Map<String, dynamic> changes =
        jsonDecode(changesBody) as Map<String, dynamic>;
    expect((changes['records'] as List<dynamic>).length, 1);
  });

  test('WebSocket 鉴权连接并响应 ping', () async {
    final PcHubServer server = PcHubServer(
      port: 0,
      token: _testToken,
      pairingCode: '1234',
    );
    await server.start();
    addTearDown(() async => server.stop());

    final WebSocket socket = await WebSocket.connect(
      'ws://127.0.0.1:${server.port}${SyncProtocol.websocketPath}?token=$_testToken',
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
  });

  test('删除后进回收站，恢复清删除标记并提升版本', () async {
    final PcHubServer server = PcHubServer(
      port: 0,
      token: _testToken,
      pairingCode: '1234',
    );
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
    final PcHubServer server = PcHubServer(
      port: 0,
      token: _testToken,
      pairingCode: '1234',
    );
    addTearDown(server.stop);

    await server.upsertMany(<CustomerContact>[_contact(uid: 'u1')]);
    await server.restore('u1');
    await server.restore('missing');
    expect(server.records.single.version, 1);
    expect(server.records.single.deletedAt, isNull);
    expect(server.recordCount, 1);
  });

  test('GET /changes 不下发 PC 专属 phone3 / records3', () async {
    final PcHubServer server = PcHubServer(
      port: 0,
      token: _testToken,
      pairingCode: '1234',
    );
    await server.start();
    addTearDown(() async => server.stop());
    final HttpClient client = HttpClient();
    addTearDown(client.close);
    final String base = 'http://127.0.0.1:${server.port}';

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
      token: _testToken,
    );
    expect(status, HttpStatus.ok);
    expect(body.contains('phone3'), isFalse);
    expect(body.contains('records3'), isFalse);
  });

  test('手机推送同 uid 不清空 PC 专属 phone3 / records3', () async {
    final PcHubServer server = PcHubServer(
      port: 0,
      token: _testToken,
      pairingCode: '1234',
    );
    await server.start();
    addTearDown(() async => server.stop());
    final HttpClient client = HttpClient();
    addTearDown(client.close);
    final String base = 'http://127.0.0.1:${server.port}';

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
    final (int status, String _) = await _send(
      client,
      'POST',
      '$base${SyncProtocol.pushPath}',
      token: _testToken,
      body: <String, dynamic>{
        'records': <Map<String, dynamic>>[fromPhone.toJson()],
      },
    );
    expect(status, HttpStatus.ok);

    final CustomerContact stored = server.recordOf('u_pc')!;
    expect(stored.version, 5);
    expect(stored.note['phone3'], '13700000000');
    expect(stored.note['records3'], isNotNull);
  });
}
