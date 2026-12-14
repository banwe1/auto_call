import 'package:auto_call_pc/pc_hub/security/pc_lock_gate.dart';
import 'package:auto_call_pc/pc_hub/security/pc_pin_store.dart';
import 'package:auto_call_pc/pc_hub/security/pc_security_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakePinStore extends PcPinStore {
  String? pin;

  @override
  Future<bool> hasPin() async => pin != null;

  @override
  Future<void> setPin(String value) async => pin = value;

  @override
  Future<bool> verify(String value) async => pin == value;

  @override
  Future<int> loadFailCount() async => 0;

  @override
  Future<void> saveFailCount(int count) async {}
}

void main() {
  testWidgets('未设置密码时显示设置页，选择"暂不设置"后进入主界面', (WidgetTester tester) async {
    final PcSecurityController controller = PcSecurityController(
      store: _FakePinStore(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: PcLockGate(controller: controller, child: const Text('HOME')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('设置登录密码'), findsOneWidget);

    await tester.tap(find.text('暂不设置'));
    await tester.pumpAndSettle();

    expect(find.text('HOME'), findsOneWidget);
    controller.dispose();
  });
}
