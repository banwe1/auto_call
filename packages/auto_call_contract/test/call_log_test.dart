import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:test/test.dart';

void main() {
  test('CallLog 编解码往返保留事件字段', () {
    final CallLog log = CallLog(
      recordId: 'call-13800000000-1700000000000-3',
      number: '13800000000',
      dialedAt: DateTime.utc(2026, 10, 1, 9, 30),
      connected: true,
      durationSec: 42,
      dialSeconds: 3,
      timeLabel: '2026/10/01 09:30:00',
      batchId: 'b1',
      batchName: '十月批次',
      source: 'manual',
      origin: 'phone',
      createdAt: DateTime.utc(2026, 10, 1, 9, 31),
    );

    final CallLog decoded = CallLog.fromJson(log.toJson());
    expect(decoded.recordId, log.recordId);
    expect(decoded.number, '13800000000');
    expect(decoded.dialedAt, DateTime.utc(2026, 10, 1, 9, 30));
    expect(decoded.connected, isTrue);
    expect(decoded.durationSec, 42);
    expect(decoded.dialSeconds, 3);
    expect(decoded.batchId, 'b1');
    expect(decoded.batchName, '十月批次');
    expect(decoded.source, 'manual');
    expect(decoded.origin, 'phone');
    expect(decoded.voided, isFalse);
  });

  test('CallLog.fromJson 缺字段时使用默认值', () {
    final CallLog decoded = CallLog.fromJson(<String, dynamic>{});
    expect(decoded.recordId, '');
    expect(decoded.number, '');
    expect(decoded.connected, isFalse);
    expect(decoded.source, 'auto');
    expect(decoded.origin, 'phone');
    expect(decoded.dialedAt, isNull);
  });

  test('sameCallAs 仅跨来源且时间相近才判为同一通', () {
    final DateTime base = DateTime.utc(2026, 10, 1, 9, 30);
    final CallLog phone = CallLog(
      recordId: 'a',
      number: '13800000000',
      dialedAt: base,
      origin: 'phone',
    );
    final CallLog pcNear = CallLog(
      recordId: 'b',
      number: '13800000000',
      dialedAt: base.add(const Duration(seconds: 20)),
      origin: 'pc',
    );
    final CallLog pcFar = CallLog(
      recordId: 'c',
      number: '13800000000',
      dialedAt: base.add(const Duration(minutes: 5)),
      origin: 'pc',
    );
    final CallLog phoneAgain = CallLog(
      recordId: 'd',
      number: '13800000000',
      dialedAt: base.add(const Duration(seconds: 10)),
      origin: 'phone',
    );

    expect(phone.sameCallAs(pcNear), isTrue);
    expect(phone.sameCallAs(pcFar), isFalse);
    // 同一来源的两条永远是两通独立电话，不合并。
    expect(phone.sameCallAs(phoneAgain), isFalse);
  });

  test('通话记录路由常量正确', () {
    expect(SyncProtocol.callsPushPath, '/api/sync/calls/push');
    expect(SyncProtocol.callsChangesPath, '/api/sync/calls/changes');
    expect(SyncProtocol.entityCallLog, 'callLog');
  });
}
