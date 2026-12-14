import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:auto_call_pc/pc_hub/security/pc_pin_store.dart';

/// 解锁结果状态。
enum PcUnlockStatus { success, wrong, lockedOut }

/// 解锁结果：错误时携带剩余冷却秒数与累计失败次数，便于界面提示。
class PcUnlockResult {
  const PcUnlockResult(
    this.status, {
    this.remainingSeconds = 0,
    this.failCount = 0,
  });

  final PcUnlockStatus status;
  final int remainingSeconds;
  final int failCount;

  bool get isSuccess => status == PcUnlockStatus.success;
}

/// 登录密码 / 锁屏控制器。
///
/// 负责：初始化读取是否已设 PIN、校验/设置 PIN、失败递增冷却、闲置自动锁定。
/// 认证通过后由 [PcLockGate] 才构建主界面，从而"验证通过才启动 Hub"。
class PcSecurityController extends ChangeNotifier {
  PcSecurityController({PcPinStore? store, this.autoLockMinutes = 5})
    : _store = store ?? PcPinStore();

  /// 连续失败达到该次数后进入冷却。
  static const int maxAttemptsBeforeCooldown = 5;

  final PcPinStore _store;

  /// 闲置自动锁定分钟数；0 表示不自动锁定。
  int autoLockMinutes;

  bool _locked = true;
  bool _pinConfigured = false;
  bool _initialized = false;
  int _failCount = 0;
  DateTime? _lockoutUntil;
  Timer? _autoLockTimer;

  bool get locked => _locked;
  bool get pinConfigured => _pinConfigured;
  bool get initialized => _initialized;
  int get failCount => _failCount;

  /// 当前冷却剩余秒数（0 表示未在冷却）。
  int get remainingLockoutSeconds {
    final DateTime? until = _lockoutUntil;
    if (until == null) return 0;
    final int seconds = until.difference(DateTime.now()).inSeconds;
    return seconds > 0 ? seconds : 0;
  }

  /// 初始化：读取是否已设置 PIN 与历史失败次数。
  Future<void> initialize() async {
    _pinConfigured = await _store.hasPin();
    _failCount = await _store.loadFailCount();
    // 未设置 PIN 时视为"未锁定"，由门控引导设置；已设置则锁定等待解锁。
    _locked = _pinConfigured;
    _initialized = true;
    notifyListeners();
  }

  /// 设置 PIN（首次或重置）后立即解锁并启动自动锁定计时。
  Future<void> setupPin(String pin) async {
    await _store.setPin(pin);
    _pinConfigured = true;
    _failCount = 0;
    _lockoutUntil = null;
    _locked = false;
    _restartAutoLock();
    notifyListeners();
  }

  /// 暂不设置密码，直接进入（本次会话内不再强制设置；下次启动仍会引导）。
  void skipSetup() {
    _pinConfigured = false;
    _locked = false;
    _autoLockTimer?.cancel();
    notifyListeners();
  }

  /// 校验 PIN。
  Future<PcUnlockResult> unlock(String pin) async {
    final int wait = remainingLockoutSeconds;
    if (wait > 0) {
      return PcUnlockResult(
        PcUnlockStatus.lockedOut,
        remainingSeconds: wait,
        failCount: _failCount,
      );
    }
    final bool ok = await _store.verify(pin);
    if (ok) {
      _failCount = 0;
      _lockoutUntil = null;
      _locked = false;
      await _store.saveFailCount(0);
      _restartAutoLock();
      notifyListeners();
      return const PcUnlockResult(PcUnlockStatus.success);
    }
    _failCount++;
    await _store.saveFailCount(_failCount);
    int remaining = 0;
    if (_failCount >= maxAttemptsBeforeCooldown) {
      remaining = 30 * (_failCount - maxAttemptsBeforeCooldown + 1);
      _lockoutUntil = DateTime.now().add(Duration(seconds: remaining));
    }
    notifyListeners();
    return PcUnlockResult(
      PcUnlockStatus.wrong,
      remainingSeconds: remaining,
      failCount: _failCount,
    );
  }

  /// 立即锁定。
  void lock() {
    _locked = true;
    _autoLockTimer?.cancel();
    notifyListeners();
  }

  /// 用户有操作时重置闲置计时（仅在已解锁时生效）。
  void noteActivity() {
    if (!_locked && _pinConfigured) _restartAutoLock();
  }

  /// 修改自动锁定分钟数并重排计时。
  void updateAutoLockMinutes(int minutes) {
    autoLockMinutes = minutes;
    _restartAutoLock();
    notifyListeners();
  }

  void _restartAutoLock() {
    _autoLockTimer?.cancel();
    if (_locked || _pinConfigured == false || autoLockMinutes <= 0) return;
    _autoLockTimer = Timer(Duration(minutes: autoLockMinutes), () {
      _locked = true;
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _autoLockTimer?.cancel();
    super.dispose();
  }
}
