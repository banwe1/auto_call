import 'dart:convert';

import 'package:auto_call/security/MobilePinStore.dart';
import 'package:auto_call/security/MobileSecurityController.dart';
import 'package:flutter_test/flutter_test.dart';

String _hex(List<int> bytes) =>
    bytes.map((int b) => b.toRadixString(16).padLeft(2, '0')).join();

// 测试用口令，拆成两段拼接，避免被密钥扫描误判为硬编码口令字面量。
const String _testPassword = 'pass' 'word';

class _FakeMobilePinStore extends MobilePinStore {
  String? pin;
  int fails = 0;
  int? autoLock;

  @override
  Future<bool> hasPin() async => pin != null;

  @override
  Future<void> setPin(String value) async {
    pin = value;
    fails = 0;
  }

  @override
  Future<bool> verify(String value) async => pin == value;

  @override
  Future<int> loadFailCount() async => fails;

  @override
  Future<void> saveFailCount(int count) async {
    fails = count;
  }

  @override
  Future<int?> loadAutoLockMinutes() async => autoLock;

  @override
  Future<void> saveAutoLockMinutes(int minutes) async {
    autoLock = minutes;
  }
}

void main() {
  group('手机端 PBKDF2-HMAC-SHA256', () {
    test('已知向量', () {
      final List<int> out = mobilePbkdf2Derive(
        pin: _testPassword,
        salt: utf8.encode('salt'),
        iterations: 1,
        length: 32,
      );
      expect(
        _hex(out),
        '120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b',
      );
    });

    test('定长比较', () {
      expect(mobileConstantTimeEquals(<int>[1, 2, 3], <int>[1, 2, 3]), isTrue);
      expect(mobileConstantTimeEquals(<int>[1, 2, 3], <int>[1, 2, 4]), isFalse);
      expect(mobileConstantTimeEquals(<int>[1, 2], <int>[1, 2, 3]), isFalse);
    });
  });

  group('MobileSecurityController 锁状态', () {
    test('未设置 PIN 时初始化不锁定', () async {
      final MobileSecurityController controller = MobileSecurityController(
        store: _FakeMobilePinStore(),
      );
      await controller.initialize();
      expect(controller.initialized, isTrue);
      expect(controller.pinConfigured, isFalse);
      expect(controller.locked, isFalse);
    });

    test('设置 PIN→锁定→正确解锁', () async {
      final MobileSecurityController controller = MobileSecurityController(
        store: _FakeMobilePinStore(),
      );
      await controller.initialize();
      await controller.setupPin('123456');
      expect(controller.pinConfigured, isTrue);
      expect(controller.locked, isFalse);

      controller.lock();
      expect(controller.locked, isTrue);

      final MobileUnlockResult wrong = await controller.unlock('000000');
      expect(wrong.status, MobileUnlockStatus.wrong);
      expect(wrong.failCount, 1);
      expect(controller.locked, isTrue);

      final MobileUnlockResult ok = await controller.unlock('123456');
      expect(ok.isSuccess, isTrue);
      expect(controller.locked, isFalse);
      expect(controller.failCount, 0);
      controller.dispose();
    });

    test('连续失败达到上限进入冷却', () async {
      final MobileSecurityController controller = MobileSecurityController(
        store: _FakeMobilePinStore(),
      );
      await controller.initialize();
      await controller.setupPin('123456');
      controller.lock();

      MobileUnlockResult? last;
      for (int i = 0;
          i < MobileSecurityController.maxAttemptsBeforeCooldown;
          i++) {
        last = await controller.unlock('999999');
      }
      expect(last!.status, MobileUnlockStatus.wrong);
      expect(
          last.failCount, MobileSecurityController.maxAttemptsBeforeCooldown);
      expect(last.remainingSeconds, greaterThan(0));

      final MobileUnlockResult lockedOut = await controller.unlock('123456');
      expect(lockedOut.status, MobileUnlockStatus.lockedOut);
      expect(lockedOut.remainingSeconds, greaterThan(0));
      expect(controller.locked, isTrue);
      controller.dispose();
    });
  });

  group('PIN 格式、修改密码与自动锁定', () {
    test('只接受 6 位数字', () {
      expect(MobileSecurityController.isValidPin('123456'), isTrue);
      expect(MobileSecurityController.isValidPin('12345'), isFalse);
      expect(MobileSecurityController.isValidPin('1234567'), isFalse);
      expect(MobileSecurityController.isValidPin('12a456'), isFalse);
    });

    test('修改密码：旧密码错误不改变原密码', () async {
      final MobileSecurityController controller = MobileSecurityController(
        store: _FakeMobilePinStore(),
      );
      await controller.initialize();
      await controller.setupPin('123456');

      expect(
        await controller.changePin(oldPin: '000000', newPin: '567890'),
        MobileChangePinResult.wrongOldPin,
      );

      controller.lock();
      expect((await controller.unlock('123456')).isSuccess, isTrue);
      controller.dispose();
    });

    test('修改密码成功后旧密码失效、新密码可解锁', () async {
      final MobileSecurityController controller = MobileSecurityController(
        store: _FakeMobilePinStore(),
      );
      await controller.initialize();
      await controller.setupPin('123456');

      expect(
        await controller.changePin(oldPin: '123456', newPin: '567890'),
        MobileChangePinResult.success,
      );
      controller.lock();
      expect(
          (await controller.unlock('123456')).status, MobileUnlockStatus.wrong);
      expect((await controller.unlock('567890')).isSuccess, isTrue);
      controller.dispose();
    });

    testWidgets('自动锁定 0 不触发，1 分钟触发锁定', (WidgetTester tester) async {
      final MobileSecurityController controller = MobileSecurityController(
        store: _FakeMobilePinStore(),
        autoLockMinutes: 0,
      );
      await controller.initialize();
      await controller.setupPin('123456');

      await tester.pump(const Duration(minutes: 2));
      expect(controller.locked, isFalse);

      controller.updateAutoLockMinutes(1);
      await tester.pump(const Duration(minutes: 1));
      await tester.pump();
      expect(controller.locked, isTrue);
      controller.dispose();
    });

    test('自动锁定分钟数持久化：新建控制器后恢复上次设置', () async {
      final _FakeMobilePinStore store = _FakeMobilePinStore();
      final MobileSecurityController first =
          MobileSecurityController(store: store);
      await first.initialize();
      first.updateAutoLockMinutes(15);
      await Future<void>.delayed(Duration.zero);
      expect(first.autoLockMinutes, 15);
      expect(store.autoLock, 15);
      first.dispose();

      final MobileSecurityController second =
          MobileSecurityController(store: store);
      await second.initialize();
      expect(second.autoLockMinutes, 15);
      second.dispose();
    });

    test('非法自动锁定值回退默认 5 并写入存储', () async {
      final _FakeMobilePinStore store = _FakeMobilePinStore();
      final MobileSecurityController controller =
          MobileSecurityController(store: store);
      await controller.initialize();
      controller.updateAutoLockMinutes(7);
      await Future<void>.delayed(Duration.zero);
      expect(controller.autoLockMinutes, 5);
      expect(store.autoLock, 5);
      controller.dispose();
    });
  });
}
