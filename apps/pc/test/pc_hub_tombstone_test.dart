import 'dart:convert';
import 'dart:io';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_storage.dart';
import 'package:flutter_test/flutter_test.dart';

const String _pairingCode = '123456';

CustomerContact _contact({
  required String uid,
  required DateTime updatedAt,
  DateTime? deletedAt,
}) {
  return CustomerContact(
    uid: uid,
    name: '客户 $uid',
    phone: '13800000000',
    tag: '测试',
    rating: 3,
    createdAt: updatedAt,
    note: const <String, dynamic>{},
    version: deletedAt == null ? 1 : 2,
    updatedAt: updatedAt,
    deletedAt: deletedAt,
  );
}

/// 落盘必失败的存储：用于验证“写盘失败不回 ACK”。
class _FailingPcHubStorage implements PcHubStorage {
  int saveAttempts = 0;

  @override
  Future<List<CustomerContact>> load() async => const <CustomerContact>[];

  @override
  Future<void> save(Iterable<CustomerContact> contacts) async {
    saveAttempts++;
    throw StateError('disk unavailable');
  }

  @override
  Future<void> saveBatches(Iterable<CallBatch> batches) async {}

  @override
  Future<void> saveCallLogs(Iterable<CallLog> calls) async {}

  @override
  Future<List<CallBatch>> loadBatches() async => const <CallBatch>[];

  @override
  Future<List<CallLog>> loadCallLogs() async => const <CallLog>[];
}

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

Future<String> _pairDevice(HttpClient client, String base) async {
  final (int status, String body) = await _send(
    client,
    'POST',
    '$base${SyncProtocol.pairPath}',
    body: <String, dynamic>{
      'pairingCode': _pairingCode,
      'deviceId': generateDeviceUuidV4(),
      'deviceName': '测试手机',
      'platform': 'android',
      'appVersion': '0.2.0',
    },
  );
  expect(status, HttpStatus.ok, reason: body);
  return (jsonDecode(body) as Map<String, dynamic>)['token'] as String;
}

void main() {
  test('维护任务只清理超过保留期的墓碑，且同步删除持久化行', () async {
    final InMemoryPcHubStorage storage = InMemoryPcHubStorage();
    final PcHubServer server = PcHubServer(
      port: 0,
      pairingCode: _pairingCode,
      autoApprovePairing: true,
      storage: storage,
    );
    await server.start();
    addTearDown(server.stop);

    final DateTime now = DateTime.now();
    final DateTime expired = now.subtract(const Duration(days: 31));
    final DateTime fresh = now.subtract(const Duration(days: 3));
    await server.upsertMany(<CustomerContact>[
      _contact(uid: 'expired', updatedAt: expired, deletedAt: expired),
      _contact(uid: 'fresh', updatedAt: fresh, deletedAt: fresh),
      _contact(uid: 'alive', updatedAt: now),
    ]);
    expect(server.recordCount, 3);

    final int removed = await server.purgeExpiredTombstones();

    expect(removed, 1);
    expect(server.recordOf('expired'), isNull);
    expect(server.recordOf('fresh'), isNotNull);
    expect(server.recordCount, 2);
    expect(
      server.deletedRecords.map((CustomerContact contact) => contact.uid),
      <String>['fresh'],
    );
    final List<CustomerContact> onDisk = await storage.load();
    expect(
      onDisk.map((CustomerContact contact) => contact.uid).toSet(),
      <String>{'fresh', 'alive'},
    );
  });

  test('没有过期墓碑时不做任何清理', () async {
    final PcHubServer server = PcHubServer(
      port: 0,
      pairingCode: _pairingCode,
      autoApprovePairing: true,
    );
    await server.start();
    addTearDown(server.stop);

    final DateTime now = DateTime.now();
    await server.upsertMany(<CustomerContact>[
      _contact(uid: 'fresh', updatedAt: now, deletedAt: now),
      _contact(uid: 'alive', updatedAt: now),
    ]);

    expect(await server.purgeExpiredTombstones(), 0);
    expect(server.recordCount, 2);
  });

  test('落盘失败时不回 ACK，push 返回 storage_error', () async {
    final _FailingPcHubStorage storage = _FailingPcHubStorage();
    final PcHubServer server = PcHubServer(
      port: 0,
      pairingCode: _pairingCode,
      autoApprovePairing: true,
      storage: storage,
    );
    await server.start();
    addTearDown(server.stop);
    final HttpClient client = HttpClient();
    addTearDown(client.close);
    final String base = 'http://127.0.0.1:${server.port}';
    final String token = await _pairDevice(client, base);

    final CustomerContact contact = _contact(
      uid: 'persist-fail',
      updatedAt: DateTime.now(),
    );
    final (int status, String body) = await _send(
      client,
      'POST',
      '$base${SyncProtocol.pushPath}',
      token: token,
      body: <String, dynamic>{
        'records': <Map<String, dynamic>>[contact.toJson()],
      },
    );

    expect(status, HttpStatus.serviceUnavailable);
    expect(
      (jsonDecode(body) as Map<String, dynamic>)['error'],
      'storage_error',
    );
    expect(storage.saveAttempts, greaterThan(0));
    expect(server.persistenceError, isNotNull);
  });
}
