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

/// 修改密码结果。
enum PcChangePinResult {
  success,
  wrongOldPin,
  invalidFormat,
  lockedOut,
  storageError,
}

/// 登录密码 / 锁屏控制器。
///
/// 负责：初始化读取是否已设 PIN、校验/设置/修改 PIN、失败递增冷却、闲置自动锁定。
/// 认证通过后由 [PcLockGate] 才构建主界面，从而“验证通过才启动 Hub”。
class PcSecurityController extends ChangeNotifier {
  PcSecurityController({PcPinStore? store, this.autoLockMinutes = 5})
    : _store = store ?? PcPinStore();

  /// 连续失败达到该次数后进入冷却。
  static const int maxAttemptsBeforeCooldown = 5;

  static final RegExp _pinPattern = RegExp(r'^\d{4,6}$');

  /// PIN 统一为 4–6 位数字。
  static bool isValidPin(String pin) => _pinPattern.hasMatch(pin);

  final PcPinStore _store;

  /// 闲置自动锁定分钟数；0 表示不自动锁定。
  int autoLockMinutes;

  bool _locked = true;
  bool _pinConfigured = false;
  bool _initialized = false;
  bool _busy = false;
  int _failCount = 0;
  DateTime? _lockoutUntil;
  Timer? _autoLockTimer;
  String? _lockError;

  /// 锁定前回调：主页注入“落盘草稿 + 停止 Hub”，失败时保持解锁。
  Future<void> Function()? onBeforeLock;

  bool get locked => _locked;
  bool get pinConfigured => _pinConfigured;
  bool get initialized => _initialized;

  /// 是否已通过安全门：已初始化、已设置 PIN 且当前未锁定。
  ///
  /// 未设置 PIN 时 `locked` 为 false，但业务界面仍被设置页挡住；
  /// 主页必须用本属性判断能否启动 Hub，避免锁屏期间开放端口。
  bool get accessGranted => _initialized && _pinConfigured && !_locked;
  bool get busy => _busy;
  int get failCount => _failCount;

  /// 最近一次锁定失败原因；成功锁定或重新解锁后清空。
  String? get lockError => _lockError;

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
    // 未设置 PIN 时视为“未锁定”，由门控引导设置；已设置则锁定等待解锁。
    _locked = _pinConfigured;
    _initialized = true;
    _lockError = null;
    notifyListeners();
  }

  /// 设置 PIN（首次或重置）后立即解锁并启动自动锁定计时。
  Future<void> setupPin(String pin) async {
    if (!isValidPin(pin)) {
      throw const FormatException('密码需为 4–6 位数字');
    }
    await _store.setPin(pin);
    _pinConfigured = true;
    _failCount = 0;
    _lockoutUntil = null;
    _locked = false;
    _lockError = null;
    _restartAutoLock();
    notifyListeners();
  }

  /// 修改 PIN：先校验旧 PIN，再写入新派生材料；旧 PIN 错误不修改任何数据。
  Future<PcChangePinResult> changePin({
    required String oldPin,
    required String newPin,
  }) async {
    if (!isValidPin(newPin)) return PcChangePinResult.invalidFormat;
    if (remainingLockoutSeconds > 0) return PcChangePinResult.lockedOut;
    _busy = true;
    notifyListeners();
    try {
      final bool ok = await _store.verify(oldPin);
      if (!ok) return PcChangePinResult.wrongOldPin;
      await _store.setPin(newPin);
      _pinConfigured = true;
      _failCount = 0;
      _lockoutUntil = null;
      await _store.saveFailCount(0);
      _restartAutoLock();
      return PcChangePinResult.success;
    } catch (_) {
      return PcChangePinResult.storageError;
    } finally {
      _busy = false;
      notifyListeners();
    }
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
      _lockError = null;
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

  /// 立即锁定（不执行 [onBeforeLock]；测试或内部状态切换使用）。
  void lock() {
    _locked = true;
    _lockError = null;
    _autoLockTimer?.cancel();
    notifyListeners();
  }

  /// 统一锁定入口：先执行 [onBeforeLock]，成功后才进入锁屏。
  ///
  /// 返回 true 表示已锁定；false 表示未锁定（未初始化、未设 PIN、已在锁定中、
  /// 正在执行其他操作，或 [onBeforeLock] 抛错）。
  Future<bool> requestLock() async {
    if (_locked || !_initialized || !_pinConfigured || _busy) return false;
    _busy = true;
    _lockError = null;
    notifyListeners();
    try {
      final Future<void> Function()? beforeLock = onBeforeLock;
      if (beforeLock != null) await beforeLock();
      _locked = true;
      _autoLockTimer?.cancel();
      notifyListeners();
      return true;
    } catch (error) {
      _lockError = error.toString();
      notifyListeners();
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// 用户有操作时重置闲置计时（仅在已解锁时生效）。
  void noteActivity() {
    if (!_locked && _pinConfigured) _restartAutoLock();
  }

  /// 修改自动锁定分钟数并重排计时。
  void updateAutoLockMinutes(int minutes) {
    const Set<int> allowed = <int>{0, 1, 5, 10, 15, 30};
    autoLockMinutes = allowed.contains(minutes) ? minutes : 5;
    _restartAutoLock();
    notifyListeners();
  }

  void _restartAutoLock() {
    _autoLockTimer?.cancel();
    if (_locked || !_pinConfigured || autoLockMinutes <= 0) return;
    _autoLockTimer = Timer(Duration(minutes: autoLockMinutes), () {
      unawaited(requestLock());
    });
  }

  @override
  void dispose() {
    _autoLockTimer?.cancel();
    super.dispose();
  }
}
