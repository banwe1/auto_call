import 'package:auto_call/security/MobileLockGate.dart';
import 'package:auto_call/security/MobilePinStore.dart';
import 'package:auto_call/security/MobileSecurityController.dart';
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

Widget _app(MobileSecurityController controller, Widget home) {
  return MaterialApp(
    builder: (BuildContext context, Widget? child) => MobileLockGate(
      controller: controller,
      child: child ?? const SizedBox.shrink(),
    ),
    home: home,
  );
}

void main() {
  testWidgets('未设置密码时只显示设置页，不能跳过', (WidgetTester tester) async {
    final MobileSecurityController controller = MobileSecurityController(
      store: _FakeMobilePinStore(),
    );
    await tester.pumpWidget(
      _app(controller, const Scaffold(body: Text('HOME'))),
    );
    await tester.pumpAndSettle();

    expect(find.text('设置应用锁'), findsOneWidget);
    expect(find.text('暂不设置'), findsNothing);

    final Finder fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '123456');
    await tester.enterText(fields.at(1), '123456');
    await tester.tap(find.text('设置并进入'));
    await tester.pumpAndSettle();

    expect(find.text('HOME'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('已设置密码时启动显示锁屏，输入正确密码后进入主界面', (WidgetTester tester) async {
    final _FakeMobilePinStore store = _FakeMobilePinStore()..pin = '123456';
    final MobileSecurityController controller =
        MobileSecurityController(store: store);
    await tester.pumpWidget(
      _app(controller, const Scaffold(body: Text('HOME'))),
    );
    await tester.pumpAndSettle();

    expect(find.text('已锁定'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '123456');
    await tester.tap(find.text('解锁'));
    await tester.pumpAndSettle();

    expect(find.text('HOME'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('锁定会覆盖已打开的设置页', (WidgetTester tester) async {
    final _FakeMobilePinStore store = _FakeMobilePinStore()..pin = '123456';
    final MobileSecurityController controller =
        MobileSecurityController(store: store);
    await tester.pumpWidget(
      _app(
        controller,
        Scaffold(
          body: Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => const Scaffold(body: Text('SETTINGS')),
                ),
              ),
              child: const Text('OPEN'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '123456');
    await tester.tap(find.text('解锁'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();
    expect(find.text('SETTINGS'), findsOneWidget);

    await controller.requestLock();
    await tester.pumpAndSettle();

    expect(find.text('已锁定'), findsOneWidget);
    expect(find.text('SETTINGS'), findsNothing);
    controller.dispose();
  });
}
