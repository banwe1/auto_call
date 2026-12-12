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
  });
}