import 'dart:io';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/phone_client.dart';

const String pairingCode = '135790';

Map<String, dynamic> _contactJson(String uid) => CustomerContact(
  uid: uid,
  name: '张三',
  phone: '13800000000',
  tag: '客户',
  rating: 1,
  createdAt: DateTime.utc(2026, 12, 1),
  note: <String, dynamic>{'records': <dynamic>[]},
  version: 1,
  updatedAt: DateTime.utc(2026, 12, 1),
).toJson();

Map<String, dynamic> _batchJson(String id) => CallBatch(
  recordId: id,
  name: '十月批次',
  total: 3,
  createdAt: DateTime.utc(2026, 12, 1),
  updatedAt: DateTime.utc(2026, 12, 1),
).toJson();

Map<String, dynamic> _callJson(String id) => CallLog(
  recordId: id,
  number: '13800000000',
  dialedAt: DateTime.utc(2026, 12, 1, 9),
  connected: true,
  durationSec: 30,
  dialSeconds: 3,
  source: 'auto',
  origin: 'phone',
  createdAt: DateTime.utc(2026, 12, 1, 9, 1),
).toJson();

/// 从响应体取出 `rejected` 的 reason 列表。
List<String> _reasons(Map<String, dynamic> body) =>
    ((body['rejected'] as List<dynamic>?) ?? const <dynamic>[])
        .map(
          (dynamic item) => '${(item as Map<String, dynamic>)['reason'] ?? ''}',
        )
        .toList(growable: false);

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
    await phone.pair(pairingCode);
  });

  tearDown(() async {
    phone.close();
    await server.stop();
  });

  test('联系人推送：正常项 ACK，缺主键与非对象进 rejected', () async {
    final (int status, Map<String, dynamic> body) = await phone.postRaw(
      SyncProtocol.pushPath,
      <String, dynamic>{
        'records': <dynamic>[
          _contactJson('u1'),
          <String, dynamic>{'name': '缺少主键'},
          'not-a-map',
        ],
      },
    );

    expect(status, HttpStatus.ok);
    expect(
      (body['acked'] as Map<String, dynamic>)[SyncProtocol.entityContact],
      contains('u1'),
    );
    final List<String> reasons = _reasons(body);
    expect(reasons.length, 2);
    expect(reasons, contains(SyncRejection.reasonMissingRecordId));
    expect(reasons, contains(SyncRejection.reasonInvalidPayload));
    // 脏条目不入库，正常条目已落库。
    expect(server.records.single.uid, 'u1');
  });

  test('批次推送：正常项 ACK，非对象与缺主键进 rejected', () async {
    final (int status, Map<String, dynamic> body) = await phone.postRaw(
      SyncProtocol.batchesPushPath,
      <String, dynamic>{
        'batches': <dynamic>[
          _batchJson('b1'),
          'oops',
          <String, dynamic>{'name': '缺少主键'},
        ],
      },
    );

    expect(status, HttpStatus.ok);
    expect(
      (body['acked'] as Map<String, dynamic>)[SyncProtocol.entityCallBatch],
      contains('b1'),
    );
    final List<String> reasons = _reasons(body);
    expect(reasons.length, 2);
    expect(reasons, contains(SyncRejection.reasonInvalidPayload));
    expect(reasons, contains(SyncRejection.reasonMissingRecordId));
    expect(server.batches.single.recordId, 'b1');
  });

  test('通话推送：正常项 ACK，非对象与缺主键进 rejected', () async {
    final (int status, Map<String, dynamic> body) = await phone.postRaw(
      SyncProtocol.callsPushPath,
      <String, dynamic>{
        'calls': <dynamic>[
          _callJson('c1'),
          'oops',
          <String, dynamic>{'number': '13900000000'},
        ],
      },
    );

    expect(status, HttpStatus.ok);
    expect(
      (body['acked'] as Map<String, dynamic>)[SyncProtocol.entityCallLog],
      contains('c1'),
    );
    final List<String> reasons = _reasons(body);
    expect(reasons.length, 2);
    expect(reasons, contains(SyncRejection.reasonInvalidPayload));
    expect(reasons, contains(SyncRejection.reasonMissingRecordId));
    expect(server.callLogCount, 1);
    expect(server.callLogs.single.recordId, 'c1');
  });

  test('请求体列表不是数组时整体按空处理，不抛错', () async {
    final (int status, Map<String, dynamic> body) = await phone.postRaw(
      SyncProtocol.callsPushPath,
      <String, dynamic>{'calls': 'not-a-list'},
    );
    expect(status, HttpStatus.ok);
    expect(
      (body['acked'] as Map<String, dynamic>)[SyncProtocol.entityCallLog],
      isEmpty,
    );
    expect(_reasons(body), isEmpty);
    expect(server.callLogCount, 0);
  });
}
