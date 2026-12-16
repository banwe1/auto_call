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

Widget _app(PcSecurityController controller, Widget home) {
  return MaterialApp(
    builder: (BuildContext context, Widget? child) => PcLockGate(
      controller: controller,
      child: child ?? const SizedBox.shrink(),
    ),
    home: home,
  );
}

void main() {
  testWidgets('未设置密码时只显示设置页，不能跳过', (WidgetTester tester) async {
    final PcSecurityController controller = PcSecurityController(
      store: _FakePinStore(),
    );
    await tester.pumpWidget(
      _app(controller, const Scaffold(body: Text('HOME'))),
    );
    await tester.pumpAndSettle();

    expect(find.text('设置登录密码'), findsOneWidget);
    expect(find.text('暂不设置'), findsNothing);

    final Finder fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '1234');
    await tester.enterText(fields.at(1), '1234');
    await tester.tap(find.text('设置并进入'));
    await tester.pumpAndSettle();

    expect(find.text('HOME'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('已设置密码时启动显示锁屏，输入正确密码后进入主界面', (WidgetTester tester) async {
    final _FakePinStore store = _FakePinStore()..pin = '1234';
    final PcSecurityController controller = PcSecurityController(store: store);
    await tester.pumpWidget(
      _app(controller, const Scaffold(body: Text('HOME'))),
    );
    await tester.pumpAndSettle();

    expect(find.text('已锁定'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '1234');
    await tester.tap(find.text('解锁'));
    await tester.pumpAndSettle();

    expect(find.text('HOME'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('锁定保留主页状态，解锁后回到原内容', (WidgetTester tester) async {
    final _FakePinStore store = _FakePinStore()..pin = '1234';
    final PcSecurityController controller = PcSecurityController(store: store);
    await tester.pumpWidget(_app(controller, const _CounterHome()));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '1234');
    await tester.tap(find.text('解锁'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('加一'));
    await tester.pumpAndSettle();
    expect(find.text('计数：1'), findsOneWidget);

    await controller.requestLock();
    await tester.pumpAndSettle();
    expect(find.text('已锁定'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '1234');
    await tester.tap(find.text('解锁'));
    await tester.pumpAndSettle();

    // 锁定不再销毁主页，解锁后计数器应保持 1 而不是重建为 0。
    expect(find.text('计数：1'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('锁定会覆盖已打开的设置页', (WidgetTester tester) async {
    final _FakePinStore store = _FakePinStore()..pin = '1234';
    final PcSecurityController controller = PcSecurityController(store: store);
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

    await tester.enterText(find.byType(TextField), '1234');
    await tester.tap(find.text('解锁'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();
    expect(find.text('SETTINGS'), findsOneWidget);

    await controller.requestLock();
    await tester.pumpAndSettle();

    expect(find.text('已锁定'), findsOneWidget);
    expect(find.text('SETTINGS'), findsNothing);

    // 解锁后仍应回到锁屏前的设置页，而不是被重建回首页。
    await tester.enterText(find.byType(TextField), '1234');
    await tester.tap(find.text('解锁'));
    await tester.pumpAndSettle();
    expect(find.text('SETTINGS'), findsOneWidget);
    controller.dispose();
  });
}

class _CounterHome extends StatefulWidget {
  const _CounterHome();

  @override
  State<_CounterHome> createState() => _CounterHomeState();
}

class _CounterHomeState extends State<_CounterHome> {
  int _count = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text('计数：$_count'),
            TextButton(
              onPressed: () => setState(() => _count += 1),
              child: const Text('加一'),
            ),
          ],
        ),
      ),
    );
  }
}
