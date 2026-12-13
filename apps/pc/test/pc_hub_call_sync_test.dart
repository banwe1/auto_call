import 'dart:io';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/phone_client.dart';

const String pairingCode = '246824';

CallLog _call({
  String recordId = 'c1',
  String number = '13800000000',
  DateTime? dialedAt,
  bool connected = true,
  int durationSec = 30,
  int dialSeconds = 3,
  String origin = 'phone',
  DateTime? voidedAt,
}) {
  return CallLog(
    recordId: recordId,
    number: number,
    dialedAt: dialedAt ?? DateTime.utc(2026, 10, 1, 9, 30),
    connected: connected,
    durationSec: durationSec,
    dialSeconds: dialSeconds,
    batchId: 'b1',
    batchName: '十月批次',
    source: 'auto',
    origin: origin,
    createdAt: DateTime.utc(2026, 10, 1, 9, 31),
    voidedAt: voidedAt,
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

  test('通话推送：首次插入，重复推送计 unchanged，不增加条数', () async {
    final List<CallLog> calls = <CallLog>[_call()];

    final (int s1, Map<String, dynamic> r1) = await phone.pushCalls(calls);
    expect(s1, HttpStatus.ok);
    expect(
      (r1['acked'] as Map<String, dynamic>)[SyncProtocol.entityCallLog],
      contains('c1'),
    );
    expect((r1['stats'] as Map<String, dynamic>)['inserted'], 1);

    final (int s2, Map<String, dynamic> r2) = await phone.pushCalls(calls);
    expect(s2, HttpStatus.ok);
    final Map<String, dynamic> stats2 = r2['stats'] as Map<String, dynamic>;
    expect(stats2['inserted'], 0);
    expect(stats2['unchanged'], 1);

    expect(server.callLogCount, 1);
    expect(server.callLogs.single.number, '13800000000');
  });

  test('跨来源指纹去重：PC 补录同一通并入已有，事实不被覆盖', () async {
    // 手机上报的真实记录（时长 30 秒）。
    await phone.pushCalls(<CallLog>[_call()]);

    // 电脑补录同一通（号码相同、时间相差 20 秒），时长被填成 999。
    final (_, Map<String, dynamic> result) = await phone.pushCalls(<CallLog>[
      _call(
        recordId: 'pc1',
        origin: 'pc',
        dialedAt: DateTime.utc(2026, 10, 1, 9, 30, 20),
        durationSec: 999,
      ),
    ]);
    expect((result['stats'] as Map<String, dynamic>)['merged'], 1);

    // 仍只有一条，且保留手机的真实事实（30 秒），不被电脑的 999 覆盖。
    expect(server.callLogCount, 1);
    final CallLog kept = server.callLogs.single;
    expect(kept.recordId, 'c1');
    expect(kept.durationSec, 30);
    expect(kept.origin, 'phone');
  });

  test('不同通话全部保留，不判胜负', () async {
    final (_, Map<String, dynamic> result) = await phone.pushCalls(<CallLog>[
      _call(recordId: 'c1', number: '13800000000'),
      _call(
        recordId: 'c2',
        number: '13900000000',
        dialedAt: DateTime.utc(2026, 10, 1, 10),
      ),
    ]);
    expect((result['stats'] as Map<String, dynamic>)['inserted'], 2);
    expect(server.callLogCount, 2);
  });

  test('作废标记：同 recordId 补 voidedAt，只更新标记不新增', () async {
    await phone.pushCalls(<CallLog>[_call()]);

    final (_, Map<String, dynamic> result) = await phone.pushCalls(<CallLog>[
      _call(voidedAt: DateTime.utc(2026, 10, 2)),
    ]);
    expect((result['stats'] as Map<String, dynamic>)['merged'], 1);

    expect(server.callLogCount, 1);
    expect(server.callLogs.single.voided, isTrue);
  });

  test('增量拉取：since 过滤并返回 serverTime 游标', () async {
    await phone.pushCalls(<CallLog>[_call()]);

    final (int s1, Map<String, dynamic> first) = await phone.pullCalls();
    expect(s1, HttpStatus.ok);
    expect(callsOf(first), hasLength(1));
    expect(first['serverTime'], isNotNull);

    final DateTime future = DateTime.now().toUtc().add(
      const Duration(hours: 1),
    );
    final (_, Map<String, dynamic> empty) = await phone.pullCalls(
      since: future,
    );
    expect(callsOf(empty), isEmpty);
  });
}
