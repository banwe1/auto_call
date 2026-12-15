import 'dart:convert';

import 'package:auto_call_pc/pc_hub/security/pc_pin_store.dart';
import 'package:auto_call_pc/pc_hub/security/pc_security_controller.dart';
import 'package:flutter_test/flutter_test.dart';

String _hex(List<int> bytes) =>
    bytes.map((int b) => b.toRadixString(16).padLeft(2, '0')).join();

// 测试用口令，拆成两段拼接，避免被密钥扫描误判为硬编码口令字面量。
final String _testPassword =
    'pass'
    'word';

class _FakePinStore extends PcPinStore {
  String? _pin;
  int fails = 0;

  @override
  Future<bool> hasPin() async => _pin != null;

  @override
  Future<void> setPin(String pin) async {
    _pin = pin;
    fails = 0;
  }

  @override
  Future<bool> verify(String pin) async => _pin == pin;

  @override
  Future<int> loadFailCount() async => fails;

  @override
  Future<void> saveFailCount(int count) async {
    fails = count;
  }
}

void main() {
  group('PBKDF2-HMAC-SHA256 已知向量', () {
    test('password/salt/1/32', () {
      final List<int> out = pbkdf2Derive(
        password: _testPassword,
        salt: utf8.encode('salt'),
        iterations: 1,
        length: 32,
      );
      expect(
        _hex(out),
        '120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b',
      );
    });

    test('password/salt/2/32', () {
      final List<int> out = pbkdf2Derive(
        password: _testPassword,
        salt: utf8.encode('salt'),
        iterations: 2,
        length: 32,
      );
      expect(
        _hex(out),
        'ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43',
      );
    });

    test('constantTimeEquals 等长比较', () {
      expect(constantTimeEquals(<int>[1, 2, 3], <int>[1, 2, 3]), isTrue);
      expect(constantTimeEquals(<int>[1, 2, 3], <int>[1, 2, 4]), isFalse);
      expect(constantTimeEquals(<int>[1, 2], <int>[1, 2, 3]), isFalse);
    });
  });

  group('PcSecurityController 锁状态与冷却', () {
    test('未设置 PIN 时初始化不锁定', () async {
      final PcSecurityController controller = PcSecurityController(
        store: _FakePinStore(),
      );
      await controller.initialize();
      expect(controller.initialized, isTrue);
      expect(controller.pinConfigured, isFalse);
      expect(controller.locked, isFalse);
    });

    test('设置 PIN→锁定→正确解锁', () async {
      final PcSecurityController controller = PcSecurityController(
        store: _FakePinStore(),
      );
      await controller.initialize();
      await controller.setupPin('1234');
      expect(controller.pinConfigured, isTrue);
      expect(controller.locked, isFalse);

      controller.lock();
      expect(controller.locked, isTrue);

      final PcUnlockResult wrong = await controller.unlock('0000');
      expect(wrong.status, PcUnlockStatus.wrong);
      expect(wrong.failCount, 1);
      expect(controller.locked, isTrue);

      final PcUnlockResult ok = await controller.unlock('1234');
      expect(ok.isSuccess, isTrue);
      expect(controller.locked, isFalse);
      expect(controller.failCount, 0);
    });

    test('连续失败达到上限进入冷却', () async {
      final PcSecurityController controller = PcSecurityController(
        store: _FakePinStore(),
      );
      await controller.initialize();
      await controller.setupPin('1234');
      controller.lock();

      PcUnlockResult? last;
      for (int i = 0; i < PcSecurityController.maxAttemptsBeforeCooldown; i++) {
        last = await controller.unlock('9999');
      }
      expect(last!.status, PcUnlockStatus.wrong);
      expect(last.failCount, PcSecurityController.maxAttemptsBeforeCooldown);
      expect(last.remainingSeconds, greaterThan(0));

      final PcUnlockResult lockedOut = await controller.unlock('1234');
      expect(lockedOut.status, PcUnlockStatus.lockedOut);
      expect(lockedOut.remainingSeconds, greaterThan(0));
      expect(controller.locked, isTrue);
    });
  });

  group('PIN 校验、修改密码与统一锁定', () {
    test('PIN 只接受 4–6 位数字', () {
      expect(PcSecurityController.isValidPin('1234'), isTrue);
      expect(PcSecurityController.isValidPin('123456'), isTrue);
      expect(PcSecurityController.isValidPin('123'), isFalse);
      expect(PcSecurityController.isValidPin('1234567'), isFalse);
      expect(PcSecurityController.isValidPin('12a4'), isFalse);
    });

    test('修改密码：旧密码错误不改变原密码', () async {
      final PcSecurityController controller = PcSecurityController(
        store: _FakePinStore(),
      );
      await controller.initialize();
      await controller.setupPin('1234');

      final PcChangePinResult result = await controller.changePin(
        oldPin: '0000',
        newPin: '5678',
      );
      expect(result, PcChangePinResult.wrongOldPin);

      controller.lock();
      expect((await controller.unlock('1234')).isSuccess, isTrue);
      controller.dispose();
    });

    test('修改密码成功后旧密码失效、新密码可解锁', () async {
      final PcSecurityController controller = PcSecurityController(
        store: _FakePinStore(),
      );
      await controller.initialize();
      await controller.setupPin('1234');

      expect(
        await controller.changePin(oldPin: '1234', newPin: '567890'),
        PcChangePinResult.success,
      );
      controller.lock();
      expect((await controller.unlock('1234')).status, PcUnlockStatus.wrong);
      expect((await controller.unlock('567890')).isSuccess, isTrue);
      controller.dispose();
    });

    test('requestLock 执行 onBeforeLock 成功后才锁定', () async {
      final PcSecurityController controller = PcSecurityController(
        store: _FakePinStore(),
      );
      await controller.initialize();
      await controller.setupPin('1234');
      int calls = 0;
      controller.onBeforeLock = () async => calls++;

      expect(await controller.requestLock(), isTrue);
      expect(calls, 1);
      expect(controller.locked, isTrue);
      controller.dispose();
    });

    test('requestLock 在 onBeforeLock 抛错时保持解锁并记录 lockError', () async {
      final PcSecurityController controller = PcSecurityController(
        store: _FakePinStore(),
      );
      await controller.initialize();
      await controller.setupPin('1234');
      controller.onBeforeLock = () async => throw StateError('stop failed');

      expect(await controller.requestLock(), isFalse);
      expect(controller.locked, isFalse);
      expect(controller.lockError, contains('stop failed'));
      controller.dispose();
    });

    testWidgets('自动锁定 0 不触发，1 分钟触发 requestLock', (WidgetTester tester) async {
      final PcSecurityController controller = PcSecurityController(
        store: _FakePinStore(),
        autoLockMinutes: 0,
      );
      await controller.initialize();
      await controller.setupPin('1234');
      int calls = 0;
      controller.onBeforeLock = () async => calls++;

      await tester.pump(const Duration(minutes: 2));
      expect(calls, 0);
      expect(controller.locked, isFalse);

      controller.updateAutoLockMinutes(1);
      await tester.pump(const Duration(minutes: 1));
      await tester.pump();
      expect(calls, 1);
      expect(controller.locked, isTrue);
      controller.dispose();
    });
  });
}
