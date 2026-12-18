import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:test/test.dart';

void main() {
  group('ConsoleState 序列化', () {
    test('toJson/fromJson 往返保持 revision 与子状态', () {
      final ConsoleState state = ConsoleState(
        revision: 7,
        direct: <String, dynamic>{
          'draftNumbers': <String>['13800000000'],
          'selectedDeviceIds': <String>['dev1'],
          'simStrategy': 'auto',
        },
        task: <String, dynamic>{
          'selectedBatchId': 'b1',
          'limits': <String, dynamic>{'perPhoneLimit': 10},
        },
        devices: <Map<String, dynamic>>[
          <String, dynamic>{'deviceId': 'dev1', 'online': true},
        ],
        updatedAt: DateTime.utc(2026, 12, 18, 1, 2, 3),
      );
      final ConsoleState back =
          ConsoleState.fromJson(state.toJson());
      expect(back.revision, 7);
      expect(back.direct['simStrategy'], 'auto');
      expect((back.direct['draftNumbers'] as List<dynamic>).first,
          '13800000000');
      expect(back.task['selectedBatchId'], 'b1');
      expect(back.devices.single['deviceId'], 'dev1');
      expect(back.updatedAt, DateTime.utc(2026, 12, 18, 1, 2, 3));
    });

    test('缺省字段安全回退', () {
      final ConsoleState back =
          ConsoleState.fromJson(<String, dynamic>{});
      expect(back.revision, 0);
      expect(back.direct, isEmpty);
      expect(back.devices, isEmpty);
    });
  });

  group('ConsoleActionResult 序列化', () {
    test('带 state 往返', () {
      final ConsoleActionResult r = ConsoleActionResult(
        success: true,
        code: ConsoleApi.codeOk,
        message: 'ok',
        revision: 3,
        state: const ConsoleState(revision: 3),
      );
      final ConsoleActionResult back =
          ConsoleActionResult.fromJson(r.toJson());
      expect(back.success, isTrue);
      expect(back.code, ConsoleApi.codeOk);
      expect(back.revision, 3);
      expect(back.state, isNotNull);
    });

    test('无 state 时不输出 state 字段', () {
      final ConsoleActionResult r = ConsoleActionResult(
        success: false,
        code: ConsoleApi.reasonDeviceBusy,
        message: '设备正忙',
        revision: 5,
      );
      expect(r.toJson().containsKey('state'), isFalse);
      final ConsoleActionResult back =
          ConsoleActionResult.fromJson(r.toJson());
      expect(back.state, isNull);
      expect(back.code, ConsoleApi.reasonDeviceBusy);
    });
  });
}
