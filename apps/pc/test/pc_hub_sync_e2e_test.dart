import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:flutter_test/flutter_test.dart';

/// 手机端最简客户端：只打 [SyncProtocol] 里定义的真实路由。
///
/// 用于验证配对鉴权、增量拉取、推送合并与 WebSocket 实时通知这条完整链路，
/// 不引入任何手机端业务代码。
class PhoneClient {
  PhoneClient({required this.baseUrl});

  final String baseUrl;
  final HttpClient _client = HttpClient();
  String? token;

  Future<(int, Map<String, dynamic>)> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool authorized = true,
  }) async {
    final Uri uri = Uri.parse('$baseUrl$path')
        .replace(queryParameters: query);
    final HttpClientRequest request = await _client.openUrl(method, uri);
    if (authorized && token != null) {
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer $token',
      );
    }
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
    }
    final HttpClientResponse response = await request.close();
    final String text = await utf8.decoder.bind(response).join();
    final Map<String, dynamic> decoded = text.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(text) as Map<String, dynamic>;
    return (response.statusCode, decoded);
  }

  Future<(int, Map<String, dynamic>)> health() =>
      _send('GET', SyncProtocol.healthPath, authorized: false);

  Future<(int, Map<String, dynamic>)> pair(String code) async {
    final (int status, Map<String, dynamic> body) = await _send(
      'POST',
      SyncProtocol.pairPath,
      body: <String, dynamic>{'pairingCode': code},
      authorized: false,
    );
    if (status == HttpStatus.ok) {
      final Object? issued = body['token'];
      token = issued?.toString();
    }
    return (status, body);
  }

  Future<(int, Map<String, dynamic>)> pull({DateTime? since}) => _send(
        'GET',
        SyncProtocol.changesPath,
        query: since == null
            ? null
            : <String, String>{'since': since.toIso8601String()},
      );

  Future<(int, Map<String, dynamic>)> push(
    List<CustomerContact> records,
  ) =>
      _send(
        'POST',
        SyncProtocol.pushPath,
        body: <String, dynamic>{
          'records': records
              .map((CustomerContact contact) => contact.toJson())
              .toList(growable: false),
        },
      );

  Future<WebSocket> openSocket() => WebSocket.connect(
        '${baseUrl.replaceFirst('http://', 'ws://')}'
        '${SyncProtocol.websocketPath}?token=$token',
      );

  void close() => _client.close(force: true);
}

List<CustomerContact> _recordsOf(
  Map<String, dynamic> body, [
  String key = 'records',
]) {
  final dynamic raw = body[key];
  if (raw is! List) return <CustomerContact>[];
  return raw.whereType<Map<dynamic, dynamic>>().map((Map<dynamic, dynamic> item) {
    final Map<String, dynamic> json = item.map(
      (dynamic key, dynamic value) => MapEntry<String, dynamic>(
        key.toString(),
        value,
      ),
    );
    return CustomerContact.fromJson(json);
  }).toList(growable: false);
}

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
const String pairingCode = '2468';

void main() {
  late PcHubServer server;
  late PhoneClient phone;

  setUp(() async {
    server = PcHubServer(port: 0, pairingCode: pairingCode);
    await server.start();
    phone = PhoneClient(baseUrl: 'http://127.0.0.1:${server.port}');
  });

  tearDown(() async {
    phone.close();
    await server.stop();
  });

  test('health 公开，未配对与错配对码被拒，配对后拿到 token', () async {
    final (int healthStatus, Map<String, dynamic> health) =
        await phone.health();
    expect(healthStatus, HttpStatus.ok);
    expect(health['status'], 'ok');
    expect(health['pairingRequired'], isTrue);
    expect(health['protocol'], SyncProtocol.version);
    expect(health['port'], server.port);

    final (int deniedStatus, _) = await phone.pull();
    expect(deniedStatus, HttpStatus.unauthorized);

    final (int wrongStatus, Map<String, dynamic> wrong) =
        await phone.pair('0000');
    expect(wrongStatus, HttpStatus.unauthorized);
    expect(wrong['error'], 'invalid_pairing_code');
    expect(phone.token, isNull);

    final (int pairStatus, Map<String, dynamic> paired) =
        await phone.pair(pairingCode);
    expect(pairStatus, HttpStatus.ok);
    expect(phone.token, isNotNull);
    expect(phone.token, paired['token']);
    expect(paired['port'], server.port);

    final (int okStatus, Map<String, dynamic> changes) = await phone.pull();
    expect(okStatus, HttpStatus.ok);
    expect(_recordsOf(changes), isEmpty);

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
    final CustomerContact phoneCopy = _recordsOf(firstPull).single;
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
    final List<CustomerContact> remote = _recordsOf(incremental);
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
    expect(_recordsOf(accepted, 'saved').single.name, '手机改名');
    expect(accepted['toPush'], isEmpty);
    expect(server.records.firstWhere((CustomerContact c) => c.uid == 'u1').version, 3);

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
    expect(_recordsOf(rejected, 'saved'), isEmpty);
    final List<CustomerContact> handedBack = _recordsOf(rejected, 'toPush');
    final CustomerContact keptByPc =
        handedBack.firstWhere((CustomerContact c) => c.uid == 'u2');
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
    expect(_recordsOf(created).single.uid, 'u3');

    await server.delete('u3');
    final Map<String, dynamic> deleted = await nextMessage();
    final CustomerContact tombstone = _recordsOf(deleted).single;
    expect(tombstone.uid, 'u3');
    expect(tombstone.deleted, isTrue);
    expect(server.records, isEmpty);

    final (_, Map<String, dynamic> afterDelete) = await phone.pull(
      since: DateTime.utc(2026, 3, 2),
    );
    expect(
      _recordsOf(afterDelete).any(
        (CustomerContact contact) => contact.uid == 'u3' && contact.deleted,
      ),
      isTrue,
    );

    await server.restore('u3');
    final Map<String, dynamic> restored = await nextMessage();
    final CustomerContact revived = _recordsOf(restored).single;
    expect(revived.uid, 'u3');
    expect(revived.deleted, isFalse);
    expect(revived.version, greaterThan(tombstone.version));

    final (_, Map<String, dynamic> fullPull) = await phone.pull();
    expect(_recordsOf(fullPull).single.deleted, isFalse);
    expect(server.records.single.uid, 'u3');
  });
}