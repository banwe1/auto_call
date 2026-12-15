import 'package:auto_call_pc/pc_hub/security/pc_pin_store.dart';
import 'package:auto_call_pc/pc_hub/security/pc_security_controller.dart';
import 'package:auto_call_pc/pc_hub/security/pc_security_settings_card.dart';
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
  testWidgets('安全卡显示状态、自动锁定下拉与修改密码入口', (WidgetTester tester) async {
    final PcSecurityController controller = PcSecurityController(
      store: _FakePinStore(),
    );
    await controller.initialize();
    await controller.setupPin('1234');
    int autoLock = 5;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (BuildContext context, StateSetter setState) {
              return SingleChildScrollView(
                child: PcSecuritySettingsCard(
                  controller: controller,
                  autoLockMinutes: autoLock,
                  onAutoLockChanged: (int minutes) {
                    setState(() => autoLock = minutes);
                  },
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('安全设置'), findsOneWidget);
    expect(find.text('已设置登录密码'), findsOneWidget);
    expect(find.text('修改密码'), findsOneWidget);
    expect(find.text('立即锁定'), findsOneWidget);

    await tester.tap(find.byType(DropdownButton<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('10 分钟').last);
    await tester.pumpAndSettle();
    expect(autoLock, 10);

    await tester.tap(find.text('修改密码'));
    await tester.pumpAndSettle();
    expect(find.text('修改登录密码'), findsOneWidget);

    final Finder fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '1234');
    await tester.enterText(fields.at(1), '5678');
    await tester.enterText(fields.at(2), '5678');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(find.text('登录密码已修改'), findsOneWidget);
    controller.dispose();
  });
}
