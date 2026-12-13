import 'package:auto_call/services/CallLogSyncService.dart';
import 'package:auto_call/services/DialHistoryStore.dart';
import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:flutter_test/flutter_test.dart';

DialRecord _record({
  String number = '13800000000',
  bool connected = true,
  int talkSec = 30,
  int dialSec = 3,
  DateTime? at,
  String source = 'auto',
}) {
  return DialRecord(
    number: number,
    connected: connected,
    talkSec: talkSec,
    dialSec: dialSec,
    at: at ?? DateTime.utc(2026, 10, 1, 9, 30),
    timeLabel: '2026/10/01 09:30:00',
    batchId: 'b1',
    batchName: '十月批次',
    source: source,
  );
}

CallLog _log({
  String recordId = 'c1',
  String number = '13800000000',
  DateTime? dialedAt,
  int durationSec = 30,
  String origin = 'phone',
  DateTime? voidedAt,
}) {
  return CallLog(
    recordId: recordId,
    number: number,
    dialedAt: dialedAt ?? DateTime.utc(2026, 10, 1, 9, 30),
    durationSec: durationSec,
    origin: origin,
    voidedAt: voidedAt,
  );
}

void main() {
  test('同一通电话生成稳定 recordId', () {
    final DateTime at = DateTime.utc(2026, 10, 1, 9, 30);
    final String a = CallLogSyncService.recordIdFor(
      number: '13800000000',
      dialedAt: at,
      dialSeconds: 3,
    );
    final String b = CallLogSyncService.recordIdFor(
      number: '13800000000',
      dialedAt: at,
      dialSeconds: 3,
    );
    final String c = CallLogSyncService.recordIdFor(
      number: '13800000000',
      dialedAt: at,
      dialSeconds: 5,
    );
    expect(a, b);
    expect(a, isNot(c));
  });

  test('toRecord / fromRecord 往返保留事实字段', () {
    final DialRecord record = _record(source: 'manual');
    final CallLog log = CallLogSyncService.toRecord(record);
    expect(log.number, '13800000000');
    expect(log.durationSec, 30);
    expect(log.dialSeconds, 3);
    expect(log.origin, 'phone');
    expect(log.source, 'manual');
    expect(log.dialedAt, record.at);

    final DialRecord back = CallLogSyncService.fromRecord(log);
    expect(back.number, record.number);
    expect(back.talkSec, record.talkSec);
    expect(back.dialSec, record.dialSec);
    expect(back.source, 'manual');
    expect(back.timeLabel, record.timeLabel);
  });

  test('mergeEvents 并集：本地优先，事实不被远端覆盖', () {
    final List<CallLog> local = <CallLog>[_log(durationSec: 30)];
    final List<CallLog> remote = <CallLog>[
      _log(recordId: 'c1', durationSec: 999),
      _log(recordId: 'c2', number: '13900000000'),
    ];
    final List<CallLog> merged = CallLogSyncService.mergeEvents(local, remote);
    final Map<String, CallLog> byId = <String, CallLog>{
      for (final CallLog c in merged) c.recordId: c,
    };
    expect(byId.length, 2);
    expect(byId['c1']!.durationSec, 30);
    expect(byId.containsKey('c2'), isTrue);
  });

  test('mergeEvents 跨来源指纹合并：同号码相近时间只保留一条', () {
    final List<CallLog> local = <CallLog>[_log(recordId: 'p1')];
    final List<CallLog> remote = <CallLog>[
      _log(
        recordId: 'pc1',
        origin: 'pc',
        dialedAt: DateTime.utc(2026, 10, 1, 9, 30, 20),
      ),
    ];
    final List<CallLog> merged = CallLogSyncService.mergeEvents(local, remote);
    expect(merged.length, 1);
    expect(merged.single.recordId, 'p1');
    expect(merged.single.origin, 'phone');
  });

  test('mergeEvents 传播作废标记但不改事实', () {
    final List<CallLog> local = <CallLog>[_log(durationSec: 30)];
    final List<CallLog> remote = <CallLog>[
      _log(durationSec: 999, voidedAt: DateTime.utc(2026, 10, 2)),
    ];
    final List<CallLog> merged = CallLogSyncService.mergeEvents(local, remote);
    expect(merged.single.voided, isTrue);
    expect(merged.single.durationSec, 30);
  });

  test('dirty 按拨号时间筛选增量', () {
    final List<CallLog> calls = <CallLog>[
      _log(recordId: 'old', dialedAt: DateTime.utc(2026, 10, 1)),
      _log(recordId: 'new', dialedAt: DateTime.utc(2026, 10, 9)),
    ];
    final List<CallLog> dirty = CallLogSyncService.dirty(
      calls,
      since: DateTime.utc(2026, 10, 5),
    );
    expect(dirty.single.recordId, 'new');
    expect(CallLogSyncService.dirty(calls), hasLength(2));
  });
}
