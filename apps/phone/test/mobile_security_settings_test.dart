import 'package:auto_call/security/MobilePinStore.dart';
import 'package:auto_call/security/MobileSecurityController.dart';
import 'package:auto_call/security/MobileSecuritySettingsCard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeMobilePinStore extends MobilePinStore {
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

  @override
  Future<int?> loadAutoLockMinutes() async => null;

  @override
  Future<void> saveAutoLockMinutes(int minutes) async {}
}

void main() {
  testWidgets('应用锁卡片显示状态、自动锁定与操作入口', (WidgetTester tester) async {
    final MobileSecurityController controller = MobileSecurityController(
      store: _FakeMobilePinStore()..pin = '123456',
    );
    await controller.initialize();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MobileSecuritySettingsCard(controller: controller),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('应用锁'), findsOneWidget);
    expect(find.text('已设置应用锁密码'), findsOneWidget);
    expect(find.text('自动锁定'), findsOneWidget);
    expect(find.text('修改密码'), findsOneWidget);
    expect(find.text('立即锁定'), findsOneWidget);

    await tester.tap(find.text('立即锁定'));
    await tester.pumpAndSettle();
    expect(controller.locked, isTrue);
    controller.dispose();
  });
}
