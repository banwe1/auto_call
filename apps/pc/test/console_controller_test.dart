import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/console/console_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<DialTask> sentTasks;
  late List<DialControl> sentControls;
  late Set<String> onlineIds;
  late Map<String, bool> running;
  late DateTime now;

  ConsoleController build() => ConsoleController(
    deviceSnapshot: () => <Map<String, dynamic>>[
      for (final String id in <String>{'dev1', 'dev2'})
        <String, dynamic>{
          'deviceId': id,
          'online': onlineIds.contains(id),
          'running': running[id] ?? false,
          'paused': false,
        },
    ],
    sendDialTask: (List<String> ids, DialTask t) {
      sentTasks.add(t);
      return ids.every(onlineIds.contains);
    },
    sendControl: (List<String> ids, DialControl c) {
      sentControls.add(c);
      return ids.every(onlineIds.contains);
    },
    requestBatches: (List<String> ids, String rid) {},
    isOnline: (String id) => onlineIds.contains(id),
    clock: () => now,
  );

  setUp(() {
    sentTasks = <DialTask>[];
    sentControls = <DialControl>[];
    onlineIds = <String>{'dev1', 'dev2'};
    running = <String, bool>{};
    now = DateTime.utc(2026, 12, 18);
  });

  test('选机+草稿+立即拨号：下发 autoStart 任务并占用设备', () {
    final ConsoleController c = build();
    c.handleAction(<String, dynamic>{
      'action': 'select_devices',
      'page': 'direct',
      'deviceIds': <String>['dev1'],
    });
    c.handleAction(<String, dynamic>{
      'action': 'update_draft_preview',
      'numbers': <String>['13800000000', '13900000000'],
    });
    final ConsoleActionResult r = c.handleAction(<String, dynamic>{
      'action': 'direct_dial',
    });
    expect(r.success, isTrue);
    expect(sentTasks.length, 1);
    expect(sentTasks.single.autoStart, isTrue);
    expect(
      sentTasks.single.items.map((DialTaskItem e) => e.phone).toList(),
      <String>['13800000000', '13900000000'],
    );
    // 已占用 → 再次立即拨号被拒绝。
    final ConsoleActionResult r2 = c.handleAction(<String, dynamic>{
      'action': 'direct_dial',
    });
    expect(r2.success, isFalse);
    expect(r2.code, ConsoleApi.reasonDeviceBusy);
  });

  test('被拒回执清除设备占用：可再次立即拨号', () {
    final ConsoleController c = build();
    c.handleAction(<String, dynamic>{
      'action': 'select_devices',
      'page': 'direct',
      'deviceIds': <String>['dev1'],
    });
    c.handleAction(<String, dynamic>{
      'action': 'update_draft_preview',
      'numbers': <String>['13800000000'],
    });
    expect(
      c.handleAction(<String, dynamic>{'action': 'direct_dial'}).success,
      isTrue,
    );
    // 占用中：再次立即拨号被本地拒绝（设备正忙）。
    expect(
      c.handleAction(<String, dynamic>{'action': 'direct_dial'}).code,
      ConsoleApi.reasonDeviceBusy,
    );
    // 手机回执拒绝 → 解除占用。
    c.onDialAck('dev1', 'direct_x', false, '手机不在前台', 'FOREGROUND_REQUIRED');
    expect(
      c.handleAction(<String, dynamic>{'action': 'direct_dial'}).success,
      isTrue,
    );
  });

  test('手机状态回落为未运行：解除占用（避免自然结束后假忙）', () {
    final ConsoleController c = build();
    c.handleAction(<String, dynamic>{
      'action': 'select_devices',
      'page': 'direct',
      'deviceIds': <String>['dev1'],
    });
    c.handleAction(<String, dynamic>{
      'action': 'update_draft_preview',
      'numbers': <String>['13800000000'],
    });
    expect(
      c.handleAction(<String, dynamic>{'action': 'direct_dial'}).success,
      isTrue,
    );
    // 手机上报拨号中：保持占用。
    c.onDialStatus('dev1', true, 'countdown');
    expect(
      c.handleAction(<String, dynamic>{'action': 'direct_dial'}).code,
      ConsoleApi.reasonDeviceBusy,
    );
    // 手机上报已停止：解除占用。
    c.onDialStatus('dev1', false, 'stopped');
    expect(
      c.handleAction(<String, dynamic>{'action': 'direct_dial'}).success,
      isTrue,
    );
  });

  test('离线设备立即拨号被拒绝', () {
    final ConsoleController c = build();
    c.handleAction(<String, dynamic>{
      'action': 'select_devices',
      'page': 'direct',
      'deviceIds': <String>['dev1'],
    });
    c.handleAction(<String, dynamic>{
      'action': 'update_draft_preview',
      'numbers': <String>['13800000000'],
    });
    onlineIds = <String>{'dev2'};
    final ConsoleActionResult r = c.handleAction(<String, dynamic>{
      'action': 'direct_dial',
    });
    expect(r.success, isFalse);
    expect(r.code, ConsoleApi.reasonDeviceOffline);
  });

  test('装载批次为 PENDING_START（不自动拨号），再启动发 start_batch', () {
    final ConsoleController c = build();
    c.handleAction(<String, dynamic>{
      'action': 'select_devices',
      'page': 'task',
      'deviceIds': <String>['dev1'],
    });
    c.handleAction(<String, dynamic>{
      'action': 'select_batch',
      'batchId': 'b1',
    });
    final ConsoleActionResult armed = c.handleAction(<String, dynamic>{
      'action': 'send_dial_task',
    });
    expect(armed.success, isTrue);
    expect(sentControls.single.action, 'arm_batch');
    expect(sentControls.single.batchId, 'b1');
    final ConsoleActionResult started = c.handleAction(<String, dynamic>{
      'action': 'start_batch',
    });
    expect(started.success, isTrue);
    expect(sentControls.last.action, 'start_batch');
  });

  test('启动即自动装载：未预先 arm 时先发 arm_batch 再 start_batch', () {
    final ConsoleController c = build();
    c.handleAction(<String, dynamic>{
      'action': 'select_devices',
      'page': 'task',
      'deviceIds': <String>['dev1'],
    });
    c.handleAction(<String, dynamic>{
      'action': 'select_batch',
      'batchId': 'b1',
    });
    final ConsoleActionResult started = c.handleAction(<String, dynamic>{
      'action': 'start_batch',
    });
    expect(started.success, isTrue);
    expect(sentControls.length, 2);
    expect(sentControls[0].action, 'arm_batch');
    expect(sentControls[0].batchId, 'b1');
    expect(sentControls[1].action, 'start_batch');
    expect(sentControls[1].batchId, 'b1');
  });

  test('停止释放占用后可再次拨号', () {
    final ConsoleController c = build();
    c.handleAction(<String, dynamic>{
      'action': 'select_devices',
      'page': 'direct',
      'deviceIds': <String>['dev1'],
    });
    c.handleAction(<String, dynamic>{
      'action': 'update_draft_preview',
      'numbers': <String>['13800000000'],
    });
    expect(
      c.handleAction(<String, dynamic>{'action': 'direct_dial'}).success,
      isTrue,
    );
    expect(
      c.handleAction(<String, dynamic>{'action': 'stop_batch'}).success,
      isTrue,
    );
    expect(
      c.handleAction(<String, dynamic>{'action': 'direct_dial'}).success,
      isTrue,
    );
  });

  test('revision 递增且快照反映草稿预览', () {
    final ConsoleController c = build();
    final int r0 = c.revision;
    c.handleAction(<String, dynamic>{
      'action': 'update_draft_preview',
      'numbers': <String>['138', 'not-a-number'],
    });
    expect(c.revision, greaterThan(r0));
    final ConsoleState snap = c.snapshot();
    expect(snap.direct['draftNumbers'], <String>['138', 'not-a-number']);
    expect((snap.direct['preview'] as Map<String, dynamic>)['invalid'], 1);
  });

  test('重复 requestId 的立即拨号只下发一次', () {
    final ConsoleController c = build();
    c.handleAction(<String, dynamic>{
      'action': 'select_devices',
      'page': 'direct',
      'deviceIds': <String>['dev1'],
    });
    c.handleAction(<String, dynamic>{
      'action': 'update_draft_preview',
      'numbers': <String>['13800000000'],
    });
    final ConsoleActionResult r1 = c.handleAction(<String, dynamic>{
      'action': 'direct_dial',
      'requestId': 'req-1',
    });
    expect(r1.success, isTrue);
    expect(sentTasks.length, 1);
    // 同一 requestId 重发：仍成功但不重复下发。
    final ConsoleActionResult r2 = c.handleAction(<String, dynamic>{
      'action': 'direct_dial',
      'requestId': 'req-1',
    });
    expect(r2.success, isTrue);
    expect(r2.message, contains('重复'));
    expect(sentTasks.length, 1);
  });

  test('重复 draftId 的发送拨号任务只装载一次', () {
    final ConsoleController c = build();
    c.handleAction(<String, dynamic>{
      'action': 'select_devices',
      'page': 'task',
      'deviceIds': <String>['dev1'],
    });
    c.handleAction(<String, dynamic>{
      'action': 'select_batch',
      'batchId': 'b1',
    });
    final ConsoleActionResult r1 = c.handleAction(<String, dynamic>{
      'action': 'send_dial_task',
      'draftId': 'd-1',
    });
    expect(r1.success, isTrue);
    expect(sentControls.length, 1);
    final ConsoleActionResult r2 = c.handleAction(<String, dynamic>{
      'action': 'send_dial_task',
      'draftId': 'd-1',
    });
    expect(r2.success, isTrue);
    expect(sentControls.length, 1);
  });

  test('markExternalMutation 递增 revision 让轮询端感知外部下发', () {
    final ConsoleController c = build();
    final int r0 = c.revision;
    c.markExternalMutation();
    expect(c.revision, greaterThan(r0));
  });

  test('拨号状态上报递增 revision 并通知监听者（长轮询/界面据此刷新）', () {
    final ConsoleController c = build();
    int calls = 0;
    void listener() => calls++;
    c.addRevisionListener(listener);
    final int r0 = c.revision;
    // 运行中的进度上报也要递增，否则 PC/WPS 进度会停在旧值。
    c.onDialStatus('dev1', true, 'countdown');
    expect(c.revision, greaterThan(r0));
    expect(calls, greaterThan(0));
    // 注销后不再收到通知。
    c.removeRevisionListener(listener);
    final int before = calls;
    c.onDialStatus('dev1', true, 'countdown');
    expect(calls, before);
  });
}
