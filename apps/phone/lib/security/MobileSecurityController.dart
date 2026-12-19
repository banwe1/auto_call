import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'MobilePinStore.dart';

/// 解锁结果状态。
enum MobileUnlockStatus { success, wrong, lockedOut }

/// 解锁结果：错误时携带剩余冷却秒数与累计失败次数，便于界面提示。
class MobileUnlockResult {
  const MobileUnlockResult(
    this.status, {
    this.remainingSeconds = 0,
    this.failCount = 0,
  });

  final MobileUnlockStatus status;
  final int remainingSeconds;
  final int failCount;

  bool get isSuccess => status == MobileUnlockStatus.success;
}

/// 修改 PIN 结果。
enum MobileChangePinResult {
  success,
  wrongOldPin,
  invalidFormat,
  lockedOut,
  storageError,
}

/// 手机端应用锁控制器：冷启动锁定、后台超时锁定、手动锁定、失败冷却。
class MobileSecurityController extends ChangeNotifier {
  MobileSecurityController({MobilePinStore? store, this.autoLockMinutes = 5})
      : _store = store ?? MobilePinStore();

  /// 连续失败达到该次数后进入冷却。
  static const int maxAttemptsBeforeCooldown = 5;

  /// 手机端统一使用 6 位数字 PIN。
  static final RegExp _pinPattern = RegExp(r'^\d{6}$');

  static bool isValidPin(String pin) => _pinPattern.hasMatch(pin);

  final MobilePinStore _store;

  /// 闲置自动锁定分钟数；0 表示不自动锁定。
  int autoLockMinutes;

  bool _locked = true;
  bool _pinConfigured = false;
  bool _initialized = false;
  bool _busy = false;
  int _failCount = 0;
  DateTime? _lockoutUntil;
  Timer? _autoLockTimer;

  bool get locked => _locked;
  bool get pinConfigured => _pinConfigured;
  bool get initialized => _initialized;
  bool get busy => _busy;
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
    try {
      _pinConfigured = await _store.hasPin();
      _failCount = await _store.loadFailCount();
      // 恢复上次设置的自动锁定分钟数，避免冷启动回到默认 5 分钟。
      final int? savedAutoLock = await _store.loadAutoLockMinutes();
      if (savedAutoLock != null) {
        autoLockMinutes = _sanitizeAutoLockMinutes(savedAutoLock);
      }
    } catch (_) {
      _pinConfigured = false;
      _failCount = 0;
    }
    // 已设置 PIN 时冷启动必须锁定；未设置时由门控引导设置。
    _locked = _pinConfigured;
    _initialized = true;
    notifyListeners();
  }

  /// 首次设置 PIN 后立即解锁并启动自动锁定计时。
  Future<void> setupPin(String pin) async {
    if (!isValidPin(pin)) {
      throw const FormatException('应用锁密码需为 6 位数字');
    }
    await _store.setPin(pin);
    _pinConfigured = true;
    _failCount = 0;
    _lockoutUntil = null;
    _locked = false;
    _restartAutoLock();
    notifyListeners();
  }

  /// 修改 PIN：先校验旧 PIN，再写入新派生材料；旧 PIN 错误不修改任何数据。
  Future<MobileChangePinResult> changePin({
    required String oldPin,
    required String newPin,
  }) async {
    if (!isValidPin(newPin)) return MobileChangePinResult.invalidFormat;
    if (remainingLockoutSeconds > 0) return MobileChangePinResult.lockedOut;
    _busy = true;
    notifyListeners();
    try {
      final bool ok = await _store.verify(oldPin);
      if (!ok) return MobileChangePinResult.wrongOldPin;
      await _store.setPin(newPin);
      _pinConfigured = true;
      _failCount = 0;
      _lockoutUntil = null;
      await _store.saveFailCount(0);
      _restartAutoLock();
      return MobileChangePinResult.success;
    } catch (_) {
      return MobileChangePinResult.storageError;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// 校验 PIN。
  Future<MobileUnlockResult> unlock(String pin) async {
    final int wait = remainingLockoutSeconds;
    if (wait > 0) {
      return MobileUnlockResult(
        MobileUnlockStatus.lockedOut,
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
      return const MobileUnlockResult(MobileUnlockStatus.success);
    }
    _failCount++;
    await _store.saveFailCount(_failCount);
    int remaining = 0;
    if (_failCount >= maxAttemptsBeforeCooldown) {
      remaining = 30 * (_failCount - maxAttemptsBeforeCooldown + 1);
      _lockoutUntil = DateTime.now().add(Duration(seconds: remaining));
    }
    notifyListeners();
    return MobileUnlockResult(
      MobileUnlockStatus.wrong,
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

  /// 统一锁定入口：未初始化、未设 PIN 或已在锁定时不重复处理。
  Future<bool> requestLock() async {
    if (_locked || !_initialized || !_pinConfigured || _busy) return false;
    _busy = true;
    notifyListeners();
    try {
      _locked = true;
      _autoLockTimer?.cancel();
      return true;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// 应用从后台恢复：离开时长达到阈值时立即锁定。
  void lockIfIdleSince(DateTime? pausedAt) {
    if (pausedAt == null || _locked || !_initialized || !_pinConfigured) {
      return;
    }
    if (autoLockMinutes <= 0) return;
    if (DateTime.now().difference(pausedAt) >=
        Duration(minutes: autoLockMinutes)) {
      lock();
    }
  }

  /// 用户有操作时重置闲置计时（仅在已解锁时生效）。
  void noteActivity() {
    if (!_locked && _pinConfigured) _restartAutoLock();
  }

  /// 允许的自动锁定分钟数档位（与设置卡片的选项保持一致）。
  static const Set<int> autoLockOptions = <int>{0, 1, 5, 10, 15, 30};

  static int _sanitizeAutoLockMinutes(int minutes) =>
      autoLockOptions.contains(minutes) ? minutes : 5;

  /// 修改自动锁定分钟数、持久化并重排计时。
  void updateAutoLockMinutes(int minutes) {
    autoLockMinutes = _sanitizeAutoLockMinutes(minutes);
    // 写入为异步，失败不阻塞界面；成功则在下次冷启动恢复该设置。
    unawaited(_store.saveAutoLockMinutes(autoLockMinutes));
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

/// 全应用唯一的手机端应用锁控制器。
final mobileSecurityControllerProvider =
    ChangeNotifierProvider<MobileSecurityController>((ref) {
  return MobileSecurityController();
});
