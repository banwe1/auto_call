import 'dart:io';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/phone_client.dart';

const String pairingCode = '246824';

CallBatch _batch({
  String recordId = 'b1',
  String name = '十月批次',
  int total = 20,
  int dialed = 0,
  int version = 1,
  DateTime? updatedAt,
  DateTime? deletedAt,
  String sourceDeviceId = 'phone-1',
}) {
  return CallBatch(
    recordId: recordId,
    name: name,
    total: total,
    dialed: dialed,
    version: version,
    createdAt: DateTime.utc(2026, 10, 1),
    sourceDeviceId: sourceDeviceId,
    updatedAt: updatedAt ?? DateTime.utc(2026, 10, 1),
    deletedAt: deletedAt,
  );
}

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

  test('批次推送幂等：首次插入，重复推送计入 unchanged 且不重复落库', () async {
    final List<CallBatch> batch = <CallBatch>[_batch()];

    final (int s1, Map<String, dynamic> r1) = await phone.pushBatches(batch);
    expect(s1, HttpStatus.ok);
    expect(
      (r1['acked'] as Map<String, dynamic>)[SyncProtocol.entityCallBatch],
      contains('b1'),
    );
    final Map<String, dynamic> stats1 = r1['stats'] as Map<String, dynamic>;
    expect(stats1['inserted'], 1);

    final (int s2, Map<String, dynamic> r2) = await phone.pushBatches(batch);
    expect(s2, HttpStatus.ok);
    final Map<String, dynamic> stats2 = r2['stats'] as Map<String, dynamic>;
    expect(stats2['inserted'], 0);
    expect(stats2['unchanged'], 1);

    expect(server.batchCount, 1);
    expect(server.batches.single.name, '十月批次');
  });

  test('批次增量拉取与墓碑：删除写 tombstone，列表隐藏但计数保留', () async {
    await phone.pushBatches(<CallBatch>[_batch()]);
    final (int s1, Map<String, dynamic> first) = await phone.pullBatches();
    expect(s1, HttpStatus.ok);
    expect(batchesOf(first).single.recordId, 'b1');

    final DateTime newer = DateTime.utc(2026, 10, 8);
    final (_, Map<String, dynamic> pushed) = await phone.pushBatches(
      <CallBatch>[_batch(version: 2, updatedAt: newer, deletedAt: newer)],
    );
    expect((pushed['stats'] as Map<String, dynamic>)['updated'], 1);

    final (_, Map<String, dynamic> changes) = await phone.pullBatches(
      since: DateTime.utc(2026, 10, 5),
    );
    final CallBatch tombstone = batchesOf(changes).single;
    expect(tombstone.deleted, isTrue);
    expect(server.batches, isEmpty);
    expect(server.batchCount, 1);
  });

  test('过期推送被 PC 回写：本地更旧时返回 toAdopt', () async {
    final DateTime newer = DateTime.utc(2026, 10, 9);
    await phone.pushBatches(<CallBatch>[
      _batch(version: 3, updatedAt: newer, name: 'PC 新名'),
    ]);

    final (_, Map<String, dynamic> result) = await phone.pushBatches(
      <CallBatch>[_batch(version: 1, updatedAt: DateTime.utc(2026, 10, 2))],
    );
    final List<CallBatch> adopt = batchesOf(result, 'toAdopt');
    expect(adopt.single.name, 'PC 新名');
    expect(adopt.single.version, 3);
  });
}
