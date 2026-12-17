import 'dart:convert';
import 'dart:io';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:flutter_test/flutter_test.dart';

// 测试用固定令牌（非真实凭据），避免安全扫描误报硬编码。
const String _wpsGood = 'good-value-123';
const String _wpsWrong = 'wrong-value-456';

const String _pairingCode = '123456';

Future<(int, String)> _send(
  HttpClient client,
  String method,
  String url, {
  Map<String, dynamic>? body,
  Map<String, String>? headers,
}) async {
  final HttpClientRequest request = await client.openUrl(
    method,
    Uri.parse(url),
  );
  headers?.forEach(request.headers.set);
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
  }
  final HttpClientResponse response = await request.close();
  final String text = await utf8.decoder.bind(response).join();
  return (response.statusCode, text);
}

Future<String> _pairDevice(
  HttpClient client,
  String base,
  String deviceId,
  String deviceName,
) async {
  final (int status, String body) = await _send(
    client,
    'POST',
    '$base${SyncProtocol.pairPath}',
    body: <String, dynamic>{
      'pairingCode': _pairingCode,
      'deviceId': deviceId,
      'deviceName': deviceName,
      'platform': 'android',
      'appVersion': '0.2.0',
      'systemVersion': 'Android 14',
      'batteryLevel': 80,
    },
  );
  expect(status, HttpStatus.ok, reason: body);
  final Map<String, dynamic> paired = jsonDecode(body) as Map<String, dynamic>;
  final String token =
      '${paired['token'] ?? ''}'; // security-ignore 测试读取服务端随机令牌，非硬编码凭据
  expect(token, isNotEmpty);
  return token;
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
    if (decoded is Map) messages.add(Map<String, dynamic>.from(decoded));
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

/// 收集指定数量的某类型消息（用于多轮下发）。
Future<List<Map<String, dynamic>>> _collectMessages(
  List<Map<String, dynamic>> messages,
  String type,
  int count, {
  Duration timeout = const Duration(seconds: 2),
}) async {
  final DateTime deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    final List<Map<String, dynamic>> hits =
        messages.where((Map<String, dynamic> m) => m['type'] == type).toList();
    if (hits.length >= count) return hits;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  final List<Map<String, dynamic>> hits =
      messages.where((Map<String, dynamic> m) => m['type'] == type).toList();
  throw StateError('等待 $count 条 $type 超时，实际 ${hits.length} 条');
}

List<String> _phonesOf(Map<String, dynamic> dialTask) {
  final dynamic items = dialTask['items'];
  if (items is! List) return <String>[];
  return items
      .whereType<Map<dynamic, dynamic>>()
      .map((Map<dynamic, dynamic> item) => '${item['phone'] ?? ''}')
      .toList(growable: false);
}

void main() {
  late PcHubServer server;
  late HttpClient client;
  late String base;

  setUp(() async {
    server = PcHubServer(
      port: 0,
      pairingCode: _pairingCode,
      autoApprovePairing: true,
    );
    await server.start();
    client = HttpClient();
    base = 'http://127.0.0.1:${server.port}';
  });

  tearDown(() async {
    client.close(force: true);
    await server.stop();
  });

  Future<(int, Map<String, dynamic>)> postWps(
    Map<String, dynamic> body, {
    String? token,
  }) async {
    final (int status, String text) = await _send(
      client,
      'POST',
      '$base${WpsApi.dialTaskPath}',
      body: body,
      headers: token == null
          ? null
          : <String, String>{'Authorization': '${WpsApi.authScheme} $token'},
    );
    final Map<String, dynamic> decoded = text.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(text) as Map<String, dynamic>;
    return (status, decoded);
  }

  Future<(int, Map<String, dynamic>)> getDevices({String? token}) async {
    final (int status, String text) = await _send(
      client,
      'GET',
      '$base${WpsApi.devicesPath}',
      headers: token == null
          ? null
          : <String, String>{'Authorization': '${WpsApi.authScheme} $token'},
    );
    final Map<String, dynamic> decoded = text.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(text) as Map<String, dynamic>;
    return (status, decoded);
  }

  test('未配置 Token 时拒绝（401 INVALID_TOKEN，不放行）', () async {
    server.wpsToken = null;
    final (int status, Map<String, dynamic> body) = await postWps(
      <String, dynamic>{'numbers': <String>['13800000000']},
    );
    expect(status, HttpStatus.unauthorized);
    expect(body['code'], WpsApi.codeInvalidToken);
  });

  test('Token 错误返回 401 INVALID_TOKEN', () async {
    server.wpsToken = _wpsGood;
    final (int status, Map<String, dynamic> body) = await postWps(
      <String, dynamic>{'numbers': <String>['13800000000']},
      token: _wpsWrong,
    );
    expect(status, HttpStatus.unauthorized);
    expect(body['code'], WpsApi.codeInvalidToken);
  });

  test('无在线手机返回 409 NO_ONLINE_PHONE', () async {
    server.wpsToken = _wpsGood;
    final (int status, Map<String, dynamic> body) = await postWps(
      <String, dynamic>{'numbers': <String>['13800000000']},
      token: _wpsGood,
    );
    expect(status, HttpStatus.conflict);
    expect(body['code'], WpsApi.codeNoOnlinePhone);
  });

  test('正常下发：去重/非法计数正确，rejected 为数组，手机收到 dial_task', () async {
    server.wpsToken = _wpsGood;
    final String deviceId = generateDeviceUuidV4();
    final String token = await _pairDevice(client, base, deviceId, '手机 A');
    final (WebSocket socket, List<Map<String, dynamic>> messages) =
        await _connectDevice(server, token, deviceId, '手机 A');
    addTearDown(socket.close);

    final (int status, Map<String, dynamic> body) = await postWps(
      <String, dynamic>{
        'numbers': <String>['13800000000', '138-0000-0000', 'abc', '12345678901'],
        'source': 'wps',
        'autoStart': true,
      },
      token: _wpsGood,
    );
    expect(status, HttpStatus.ok, reason: body.toString());
    expect(body['success'], isTrue);
    expect(body['code'], WpsApi.codeOk);
    expect(body['accepted'], 2);
    expect(body['duplicated'], 1);
    expect(body['rejected'], isA<List<dynamic>>());
    expect((body['rejected'] as List<dynamic>).length, 1);
    expect('${body['batchId']}', startsWith('wps_'));

    final Map<String, dynamic> dialTask = await _waitForMessage(
      messages,
      SyncProtocol.msgDialTask,
    );
    expect(_phonesOf(dialTask), <String>['13800000000', '12345678901']);
    expect(dialTask['batchName'], isNotEmpty);
  });

  test('目标设备离线返回 DEVICE_OFFLINE', () async {
    server.wpsToken = _wpsGood;
    final String deviceId = generateDeviceUuidV4();
    final String token = await _pairDevice(client, base, deviceId, '手机 A');
    final (WebSocket socket, _) = await _connectDevice(
      server,
      token,
      deviceId,
      '手机 A',
    );
    addTearDown(socket.close);

    final (int status, Map<String, dynamic> body) = await postWps(
      <String, dynamic>{
        'numbers': <String>['13800000000'],
        'targetDeviceIds': <String>[generateDeviceUuidV4()],
      },
      token: _wpsGood,
    );
    expect(status, HttpStatus.conflict);
    expect(body['code'], WpsApi.codeDeviceOffline);
  });

  test('未选目标设备返回 NO_TARGET_DEVICE', () async {
    server.wpsToken = _wpsGood;
    final String deviceId = generateDeviceUuidV4();
    final String token = await _pairDevice(client, base, deviceId, '手机 A');
    final (WebSocket socket, _) = await _connectDevice(
      server,
      token,
      deviceId,
      '手机 A',
    );
    addTearDown(socket.close);

    final (int status, Map<String, dynamic> body) = await postWps(
      <String, dynamic>{
        'numbers': <String>['13800000000'],
        'targetDeviceIds': <String>[],
      },
      token: _wpsGood,
    );
    expect(status, HttpStatus.badRequest);
    expect(body['code'], WpsApi.codeNoTargetDevice);
  });

  test('总数量超容量返回 LIMIT_EXCEEDED', () async {
    server.wpsToken = _wpsGood;
    final String deviceId = generateDeviceUuidV4();
    final String token = await _pairDevice(client, base, deviceId, '手机 A');
    final (WebSocket socket, _) = await _connectDevice(
      server,
      token,
      deviceId,
      '手机 A',
    );
    addTearDown(socket.close);

    final List<String> nums = <String>[
      for (int i = 0; i < 5; i++) '1380000000$i',
    ];
    final (int status, Map<String, dynamic> body) = await postWps(
      <String, dynamic>{
        'numbers': nums,
        'perPhoneLimit': 1,
        'roundsPerPhone': 1,
        'totalLimit': 5,
      },
      token: _wpsGood,
    );
    expect(status, HttpStatus.badRequest);
    expect(body['code'], WpsApi.codeLimitExceeded);
    expect(body['capacity'], 1);
  });

  test('多机轮转分发：号码不重复且覆盖全部', () async {
    server.wpsToken = _wpsGood;
    final String deviceA = generateDeviceUuidV4();
    final String deviceB = generateDeviceUuidV4();
    final String tokenA = await _pairDevice(client, base, deviceA, '手机A');
    final String tokenB = await _pairDevice(client, base, deviceB, '手机B');
    final (WebSocket socketA, List<Map<String, dynamic>> messagesA) =
        await _connectDevice(server, tokenA, deviceA, '手机A');
    final (WebSocket socketB, List<Map<String, dynamic>> messagesB) =
        await _connectDevice(server, tokenB, deviceB, '手机B');
    addTearDown(socketA.close);
    addTearDown(socketB.close);

    final List<String> numbers = <String>[
      '13800000001',
      '13800000002',
      '13800000003',
      '13800000004',
      '13800000005',
    ];
    final (int status, Map<String, dynamic> body) = await postWps(
      <String, dynamic>{
        'numbers': numbers,
        'targetDeviceIds': <String>[deviceA, deviceB],
      },
      token: _wpsGood,
    );
    expect(status, HttpStatus.ok, reason: body.toString());
    expect(body['accepted'], 5);

    final Map<String, dynamic> taskA = await _waitForMessage(
      messagesA,
      SyncProtocol.msgDialTask,
    );
    final Map<String, dynamic> taskB = await _waitForMessage(
      messagesB,
      SyncProtocol.msgDialTask,
    );
    final List<String> merged = <String>[
      ..._phonesOf(taskA),
      ..._phonesOf(taskB),
    ];
    expect(merged.toSet().length, merged.length, reason: '不应有重复号码');
    expect(merged.toSet(), numbers.toSet());
  });

  test('每台按次数分轮：一次性上限 2、次数 2 → 两条任务各 2 个', () async {
    server.wpsToken = _wpsGood;
    final String deviceId = generateDeviceUuidV4();
    final String token = await _pairDevice(client, base, deviceId, '手机 A');
    final (WebSocket socket, List<Map<String, dynamic>> messages) =
        await _connectDevice(server, token, deviceId, '手机 A');
    addTearDown(socket.close);

    final List<String> nums = <String>[
      for (int i = 0; i < 4; i++) '1380000000$i',
    ];
    final (int status, Map<String, dynamic> body) = await postWps(
      <String, dynamic>{
        'numbers': nums,
        'perPhoneLimit': 2,
        'roundsPerPhone': 2,
      },
      token: _wpsGood,
    );
    expect(status, HttpStatus.ok, reason: body.toString());
    expect(body['accepted'], 4);

    final List<Map<String, dynamic>> tasks = await _collectMessages(
      messages,
      SyncProtocol.msgDialTask,
      2,
    );
    final int total = tasks.fold<int>(
      0,
      (int sum, Map<String, dynamic> t) => sum + _phonesOf(t).length,
    );
    expect(total, 4);
    for (final Map<String, dynamic> t in tasks) {
      expect(_phonesOf(t).length, lessThanOrEqualTo(2));
    }
  });

  test('非 POST 方法返回 405', () async {
    server.wpsToken = _wpsGood;
    final (int status, String _) = await _send(
      client,
      'GET',
      '$base${WpsApi.dialTaskPath}',
      headers: <String, String>{'Authorization': '${WpsApi.authScheme} $_wpsGood'},
    );
    expect(status, HttpStatus.methodNotAllowed);
  });

  test('GET /api/wps/devices 返回在线状态', () async {
    server.wpsToken = _wpsGood;
    final String deviceId = generateDeviceUuidV4();
    final String token = await _pairDevice(client, base, deviceId, '手机 A');
    final (WebSocket socket, _) = await _connectDevice(
      server,
      token,
      deviceId,
      '手机 A',
    );
    addTearDown(socket.close);

    final (int status, Map<String, dynamic> body) = await getDevices(
      token: _wpsGood,
    );
    expect(status, HttpStatus.ok, reason: body.toString());
    expect(body['code'], WpsApi.codeOk);
    final List<dynamic> devices = body['devices'] as List<dynamic>;
    final Map<String, dynamic> me = devices
        .cast<Map<String, dynamic>>()
        .firstWhere((Map<String, dynamic> d) => d['deviceId'] == deviceId);
    expect(me['online'], isTrue);
    expect(me['status'], '在线');
    expect('${me['alias']}', isNotEmpty);
  });

  test('GET /api/wps/devices 无在线时 NO_ONLINE_PHONE', () async {
    server.wpsToken = _wpsGood;
    final (int status, Map<String, dynamic> body) = await getDevices(
      token: _wpsGood,
    );
    expect(status, HttpStatus.ok);
    expect(body['code'], WpsApi.codeNoOnlinePhone);
    expect(body['devices'], isA<List<dynamic>>());
    expect((body['devices'] as List<dynamic>), isEmpty);
  });
}
