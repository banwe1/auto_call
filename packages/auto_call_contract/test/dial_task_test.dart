import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:test/test.dart';

void main() {
  test('DialTask 编解码往返保留任务项与选项', () {
    const DialTask task = DialTask(
      taskId: 't_1',
      batchName: 'PC-20261212',
      items: <DialTaskItem>[
        DialTaskItem(uid: 'u1', phone: '13800000000', name: '张三'),
        DialTaskItem(uid: 'u2', phone: '13900000000'),
      ],
      intervalSec: 5,
      autoStart: false,
    );

    final DialTask decoded = DialTask.fromJson(task.toJson());
    expect(decoded.taskId, 't_1');
    expect(decoded.batchName, 'PC-20261212');
    expect(decoded.intervalSec, 5);
    expect(decoded.autoStart, isFalse);
    expect(decoded.items, hasLength(2));
    expect(decoded.items.first.uid, 'u1');
    expect(decoded.items.first.name, '张三');
    expect(decoded.items.last.phone, '13900000000');
  });

  test('DialTask.fromJson 缺字段时使用默认值', () {
    final DialTask decoded = DialTask.fromJson(<String, dynamic>{
      'taskId': 't_2',
    });
    expect(decoded.batchName, '');
    expect(decoded.items, isEmpty);
    expect(decoded.intervalSec, 0);
    expect(decoded.autoStart, isTrue);
  });

  test('DialControl 编解码往返', () {
    const DialControl control = DialControl(
      taskId: 't_3',
      action: 'pause',
    );
    final DialControl decoded = DialControl.fromJson(control.toJson());
    expect(decoded.taskId, 't_3');
    expect(decoded.action, 'pause');
  });

  test('DialStatus 编解码往返保留最后一条结果', () {
    const DialStatus status = DialStatus(
      taskId: 't_4',
      batchId: 'b_4',
      running: true,
      paused: false,
      index: 3,
      total: 20,
      phase: 'dialing',
      lastPhone: '13800000000',
      lastResult: DialResult(
        phone: '13800000000',
        connected: true,
        durationSec: 42,
        seq: 7,
      ),
    );

    final DialStatus decoded = DialStatus.fromJson(status.toJson());
    expect(decoded.taskId, 't_4');
    expect(decoded.batchId, 'b_4');
    expect(decoded.running, isTrue);
    expect(decoded.index, 3);
    expect(decoded.total, 20);
    expect(decoded.lastResult?.connected, isTrue);
    expect(decoded.lastResult?.durationSec, 42);
    expect(decoded.lastResult?.seq, 7);
  });

  test('BatchList 编解码往返', () {
    final BatchList list = BatchList(
      requestId: 'r_1',
      batches: <BatchSummary>[
        BatchSummary(
          id: 'b1',
          name: '早班',
          total: 20,
          dialed: 3,
          connected: 1,
          customer: 1,
          pinned: true,
          createdAt: DateTime(2026, 12, 12, 9),
        ),
      ],
    );

    final BatchList decoded = BatchList.fromJson(list.toJson());
    expect(decoded.requestId, 'r_1');
    expect(decoded.batches, hasLength(1));
    expect(decoded.batches.single.name, '早班');
    expect(decoded.batches.single.pinned, isTrue);
    expect(decoded.batches.single.createdAt, DateTime(2026, 12, 12, 9));
  });

  test('协议消息类型常量稳定', () {
    expect(SyncProtocol.msgHello, 'hello');
    expect(SyncProtocol.msgHelloAck, 'hello_ack');
    expect(SyncProtocol.msgDialTask, 'dial_task');
    expect(SyncProtocol.msgDialAck, 'dial_ack');
    expect(SyncProtocol.msgDialControl, 'dial_control');
    expect(SyncProtocol.msgDialStatus, 'dial_status');
    expect(SyncProtocol.msgBatchQuery, 'batch_query');
    expect(SyncProtocol.msgBatchList, 'batch_list');
    expect(SyncProtocol.msgSyncMode, 'sync_mode');
    expect(SyncProtocol.msgSyncModeAck, 'sync_mode_ack');
    expect(SyncProtocol.msgSyncModeSet, 'sync_mode_set');
    expect(SyncProtocol.syncModeAuto, 'auto');
    expect(SyncProtocol.syncModeManual, 'manual');
    expect(SyncProtocol.syncModes, <String>['auto', 'manual']);
  });

  test('CallBatch 同步实体 JSON round-trip 与冲突判定', () {
    final CallBatch batch = CallBatch(
      recordId: 'b_1',
      name: '上午批次',
      total: 30,
      dialed: 5,
      connected: 2,
      customer: 2,
      pinned: true,
      createdAt: DateTime.utc(2026, 10, 1),
      sourceDeviceId: 'phone-9',
      updatedAt: DateTime.utc(2026, 10, 3),
      version: 4,
      deletedAt: DateTime.utc(2026, 10, 4),
    );
    final CallBatch decoded = CallBatch.fromJson(batch.toJson());
    expect(decoded.recordId, 'b_1');
    expect(decoded.name, '上午批次');
    expect(decoded.total, 30);
    expect(decoded.pinned, isTrue);
    expect(decoded.sourceDeviceId, 'phone-9');
    expect(decoded.updatedAt, DateTime.utc(2026, 10, 3));
    expect(decoded.version, 4);
    expect(decoded.deleted, isTrue);

    final CallBatch newer = CallBatch(
      recordId: 'b_1',
      name: '更新',
      updatedAt: DateTime.utc(2026, 10, 5),
      version: 5,
    );
    expect(newer.isNewerThan(decoded), isTrue);
    expect(decoded.isNewerThan(newer), isFalse);
    expect(newer.toSummary().id, 'b_1');
  });

  test('批次同步路由常量稳定', () {
    expect(SyncProtocol.batchesPushPath, '/api/sync/batches/push');
    expect(SyncProtocol.batchesChangesPath, '/api/sync/batches/changes');
    expect(SyncProtocol.entityCallBatch, 'callBatch');
  });
}
