import 'package:flutter_test/flutter_test.dart';

import 'package:auto_call/services/DialChannel.dart';
import 'package:auto_call/services/DialServiceEngine.dart';

/// 覆盖 Aikido Deep Review #6（重复号码结果去重）与 #9（批次启动保护）。
void main() {
  group('DialResult.fromMap', () {
    test('解析原生返回的 seq 字段', () {
      final DialResult? result = DialResult.fromMap(<String, dynamic>{
        'phone': '13800138000',
        'connected': true,
        'durationSec': 12,
        'seq': 3,
      });
      expect(result, isNotNull);
      expect(result!.phone, '13800138000');
      expect(result.connected, isTrue);
      expect(result.durationSec, 12);
      expect(result.seq, 3);
    });

    test('旧版原生缺少 seq 时回落为 0', () {
      final DialResult? result = DialResult.fromMap(<String, dynamic>{
        'phone': '13800138000',
        'connected': false,
        'durationSec': 0,
      });
      expect(result?.seq, 0);
    });

    test('非 Map 输入返回 null', () {
      expect(DialResult.fromMap(null), isNull);
      expect(DialResult.fromMap('13800138000'), isNull);
    });
  });

  group('拨号结果去重（Deep Review #6）', () {
    const DialResult first = DialResult(
      phone: '13800138000',
      connected: true,
      durationSec: 30,
      seq: 1,
    );
    const DialResult firstRepeat = DialResult(
      phone: '13800138000',
      connected: true,
      durationSec: 30,
      seq: 1,
    );
    const DialResult secondSamePhone = DialResult(
      phone: '13800138000',
      connected: false,
      durationSec: 0,
      seq: 2,
    );

    test('同一 seq 的重复上报只处理一次', () {
      expect(shouldApplyDialResult(first, lastSeq: 0, lastPhone: null), isTrue);
      expect(
        shouldApplyDialResult(
          firstRepeat,
          lastSeq: first.seq,
          lastPhone: null,
        ),
        isFalse,
      );
    });

    test('同一号码的第二次结果（seq 不同）仍然计数', () {
      expect(
        shouldApplyDialResult(
          secondSamePhone,
          lastSeq: first.seq,
          lastPhone: first.phone,
        ),
        isTrue,
      );
    });

    test('旧版原生无 seq 时退回按号码去重', () {
      const DialResult legacy = DialResult(
        phone: '13800138000',
        connected: false,
        durationSec: 0,
      );
      expect(
          shouldApplyDialResult(legacy, lastSeq: 0, lastPhone: null), isTrue);
      expect(
        shouldApplyDialResult(legacy, lastSeq: 0, lastPhone: legacy.phone),
        isFalse,
      );
      const DialResult other = DialResult(
        phone: '13900139000',
        connected: false,
        durationSec: 0,
      );
      expect(
        shouldApplyDialResult(other, lastSeq: 0, lastPhone: legacy.phone),
        isTrue,
      );
    });
  });

  group('批次启动保护（Deep Review #9）', () {
    test('没有批次运行时允许启动', () {
      expect(
        DialServiceEngine.canStartBatch(
          running: false,
          activeBatchId: null,
          batchId: 'b1',
        ),
        isTrue,
      );
    });

    test('正在运行其它批次时拒绝启动', () {
      expect(
        DialServiceEngine.canStartBatch(
          running: true,
          activeBatchId: 'b1',
          batchId: 'b2',
        ),
        isFalse,
      );
    });

    test('同一批次重复启动（重跑）允许', () {
      expect(
        DialServiceEngine.canStartBatch(
          running: true,
          activeBatchId: 'b1',
          batchId: 'b1',
        ),
        isTrue,
      );
    });
  });
}
