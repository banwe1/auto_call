import 'dart:async';

import 'package:flutter/foundation.dart';

import 'PcHubClient.dart';
import 'PcHubLiveSync.dart';
import 'PcHubOutbox.dart';
import 'PcHubSettingsStore.dart';
import 'PcHubSyncService.dart';

/// 自动同步状态，供设置页展示。
enum PcHubAutoSyncPhase {
  /// 未启动。
  idle,

  /// 未配对，等待用户配对。
  unpaired,

  /// 已配对，等待下一次同步。
  ready,

  /// 正在同步。
  syncing,

  /// 上次同步失败，已安排重试。
  retrying,
}

/// 手机端 PC Hub 的自动同步编排。
///
/// - WebSocket 收到 `changes` 后去抖触发一次同步（实时）；
/// - 即使没有广播，也按 [interval] 定期同步（兜底）；
/// - 失败时把待推 UID 记进 [PcHubOutbox]，并按指数退避重试，
///   联网恢复后自动补推，不需要用户手动点「立即同步」。
class PcHubAutoSync {
  PcHubAutoSync({
    required Future<PcHubSettings> Function() loadSettings,
    required Future<PcHubSyncOutcome> Function(PcHubClient client) runSync,
    required Future<Iterable<String>> Function() pendingUids,
    Future<PcHubDeviceIdentity> Function()? loadIdentity,
    Future<int?> Function()? batteryLevelLoader,
    PcHubOutbox? outbox,
    Future<void> Function(PcHubSyncMode mode, int version)? saveMode,
    PcHubLiveSync Function(Future<Uri> Function() endpoint)? liveSyncBuilder,
    this.interval = const Duration(minutes: 5),
    this.retryBase = const Duration(seconds: 30),
    this.retryMax = const Duration(minutes: 10),
    this.liveDebounce = const Duration(milliseconds: 800),
    this.onLiveCreated,
  })  : _loadSettings = loadSettings,
        _runSync = runSync,
        _pendingUids = pendingUids,
        _loadIdentity = loadIdentity,
        _batteryLevelLoader = batteryLevelLoader,
        _outbox = outbox ?? PcHubOutbox(),
        _saveMode = saveMode,
        _createLive = liveSyncBuilder;

  final Future<PcHubSettings> Function() _loadSettings;
  final Future<PcHubSyncOutcome> Function(PcHubClient client) _runSync;
  final Future<Iterable<String>> Function() _pendingUids;
  final Future<PcHubDeviceIdentity> Function()? _loadIdentity;
  final Future<int?> Function()? _batteryLevelLoader;
  final PcHubOutbox _outbox;
  final Future<void> Function(PcHubSyncMode mode, int version)? _saveMode;
  final PcHubLiveSync Function(Future<Uri> Function() endpoint)? _createLive;

  /// 长连接创建后回调（用于注入命令处理器）。
  final void Function(PcHubLiveSync live)? onLiveCreated;

  /// 无广播时的兜底同步间隔。
  final Duration interval;

  final Duration retryBase;
  final Duration retryMax;

  /// 实时广播的去抖窗口：PC 短时间多次改动只同步一次。
  final Duration liveDebounce;

  /// 当前状态，供 UI 监听。
  final ValueNotifier<PcHubAutoSyncPhase> phase =
      ValueNotifier<PcHubAutoSyncPhase>(PcHubAutoSyncPhase.idle);

  /// 长连接状态；未启用实时同步时保持 [PcHubLiveStatus.stopped]。
  final ValueNotifier<PcHubLiveStatus> liveStatus =
      ValueNotifier<PcHubLiveStatus>(PcHubLiveStatus.stopped);

  /// 当前业务数据同步模式（auto/manual），供设置页监听。默认手动。
  final ValueNotifier<PcHubSyncMode> syncMode =
      ValueNotifier<PcHubSyncMode>(PcHubSyncMode.manual);

  PcHubSyncMode _mode = PcHubSyncMode.manual;
  int _modeVersion = 0;

  /// 长连接状态（未启用实时同步时为 null）。
  PcHubLiveSync? _live;

  final ValueNotifier<String?> lastError = ValueNotifier<String?>(null);
  final ValueNotifier<DateTime?> lastSyncedAt = ValueNotifier<DateTime?>(null);

  /// 最近一次成功同步的结果（供强制同步回执计数）。
  PcHubSyncOutcome? _lastOutcome;

  Timer? _timer;
  Timer? _liveTimer;
  bool _started = false;
  bool _syncing = false;
  bool _queued = false;
  bool _disposed = false;
  bool _wipeBlocked = false;
  int _failures = 0;

  bool get wipeBlocked => _wipeBlocked;

  /// 最近一次成功同步的结果（推/拉计数），供界面提示。
  PcHubSyncOutcome? get lastOutcome => _lastOutcome;

  /// 远程擦除期间阻断普通同步；可选拉取必须在置位前完成。
  void setWipeBlocked(bool value) {
    _wipeBlocked = value;
    if (value) {
      _timer?.cancel();
      _timer = null;
      _liveTimer?.cancel();
      _liveTimer = null;
    }
  }

  /// 待推送条数（转发自 outbox）。
  ValueNotifier<int> get pendingCount => _outbox.pendingCount;

  bool get started => _started;

  /// 启动自动同步；重复调用幂等。
  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;
    await _outbox.load();
    await reconfigure();
  }

  /// 配对状态或地址变化后重建连接与定时器。
  ///
  /// 配对成功、解除配对时都要调用。
  Future<void> reconfigure() async {
    if (_disposed) return;
    await _stopLive();
    if (_disposed) return;
    _timer?.cancel();
    _timer = null;

    final PcHubSettings settings = await _loadSettings();
    if (_disposed) return;
    // 每次（重）配置都从持久化读取当前模式，保证重连对齐最新值。
    _mode = settings.syncMode;
    _modeVersion = settings.syncModeVersion;
    syncMode.value = _mode;
    if (!settings.paired) {
      phase.value = PcHubAutoSyncPhase.unpaired;
      return;
    }
    phase.value = PcHubAutoSyncPhase.ready;
    final PcHubLiveSync Function(Future<Uri> Function())? create = _createLive;
    if (create != null) {
      final PcHubLiveSync live = create(_endpoint);
      live.status.addListener(_onLiveStatusChanged);
      _live = live;
      onLiveCreated?.call(live);
      unawaited(live.start());
    }
    // 仅自动模式才安排定时兜底同步；手动模式只保留长连接。
    if (_mode == PcHubSyncMode.auto) _scheduleNext(interval);
  }

  void _onLiveStatusChanged() {
    liveStatus.value = _live?.status.value ?? PcHubLiveStatus.stopped;
  }

  Future<Uri> _endpoint() async {
    final PcHubSettings settings = await _loadSettings();
    final Uri? base = settings.baseUri;
    final String? token = settings.token;
    if (base == null || token == null || token.isEmpty) {
      throw const PcHubException('尚未配对');
    }
    return PcHubLiveSync.uriFor(base, token);
  }

  /// 收到远端变更（WebSocket 广播）后调用：去抖合并成一次同步。
  /// 手动模式不自动同步，直接忽略广播。
  void notifyRemoteChanged() {
    if (_mode != PcHubSyncMode.auto) return;
    _liveTimer?.cancel();
    _liveTimer = Timer(liveDebounce, () => unawaited(syncNow()));
  }

  /// 应用对端（PC）下发的模式：版本较新才生效，并回写持久化。
  Future<void> applyPeerMode(String wireMode, int version) async {
    if (_disposed) return;
    if (version < _modeVersion) return; // 丢弃过期指令，保证“最新生效”
    final PcHubSyncMode incoming = parsePcHubSyncMode(wireMode);
    _mode = incoming;
    _modeVersion = version;
    syncMode.value = incoming;
    await _saveMode?.call(incoming, version);
    _applyModeScheduling();
  }

  /// 用户在手机端切换模式：本地立即生效，并上报 PC 持久化。
  Future<void> setLocalMode(PcHubSyncMode mode) async {
    if (_disposed) return;
    final int version = DateTime.now().millisecondsSinceEpoch;
    _mode = mode;
    _modeVersion = version;
    syncMode.value = mode;
    await _saveMode?.call(mode, version);
    _applyModeScheduling();
    _live?.reportLocalMode(pcHubSyncModeToWire(mode), version);
  }

  /// 依据当前模式调整定时与去抖：auto 排定时，manual 全部取消。
  void _applyModeScheduling() {
    if (_mode == PcHubSyncMode.auto) {
      if (phase.value != PcHubAutoSyncPhase.unpaired) {
        _scheduleNext(interval);
      }
    } else {
      _timer?.cancel();
      _timer = null;
      _liveTimer?.cancel();
      _liveTimer = null;
    }
  }

  /// PC 远程请求立即同步：执行一次并返回 ok 与本次推/拉实体数，用于回执。
  /// 推/拉数包含联系人、通话记录与拨号批次三个通道，便于 PC 端如实提示。
  Future<({bool ok, int pushed, int pulled})> forceSync() async {
    if (_disposed || _wipeBlocked) {
      return (ok: false, pushed: 0, pulled: 0);
    }
    await syncNow();
    final PcHubSyncOutcome? outcome = _lastOutcome;
    final bool ok = lastError.value == null &&
        phase.value != PcHubAutoSyncPhase.retrying &&
        phase.value != PcHubAutoSyncPhase.syncing &&
        phase.value != PcHubAutoSyncPhase.unpaired;
    return (
      ok: ok,
      pushed: (outcome?.pushed ?? 0) +
          (outcome?.batchesPushed ?? 0) +
          (outcome?.callsPushed ?? 0),
      pulled: (outcome?.pulled ?? 0) +
          (outcome?.batchesPulled ?? 0) +
          (outcome?.callsPulled ?? 0),
    );
  }

  /// 立即同步一次（设置页按钮也复用此入口）。
  Future<void> syncNow() async {
    if (_disposed || _wipeBlocked) return;
    if (_syncing) {
      _queued = true;
      return;
    }
    final PcHubSettings settings = await _loadSettings();
    if (_disposed) return;
    if (!settings.paired) {
      phase.value = PcHubAutoSyncPhase.unpaired;
      return;
    }
    final Uri? base = settings.baseUri;
    final String? token = settings.token;
    if (base == null || token == null) {
      phase.value = PcHubAutoSyncPhase.unpaired;
      return;
    }
    _syncing = true;
    phase.value = PcHubAutoSyncPhase.syncing;
    try {
      final PcHubDeviceIdentity? identity = await _loadIdentity?.call();
      final int? battery = await _batteryLevelLoader?.call();
      if (_disposed) return;
      final PcHubClient client = PcHubClient(
        baseUri: base,
        token: token,
        deviceId: identity?.deviceId,
        deviceName: identity?.name ?? '我的手机',
        batteryLevel: battery,
      );
      final PcHubSyncOutcome outcome = await _runSync(client);
      if (_disposed) return;
      _lastOutcome = outcome;
      _failures = 0;
      lastError.value = null;
      lastSyncedAt.value = DateTime.now();
      phase.value = PcHubAutoSyncPhase.ready;
      if (_mode == PcHubSyncMode.auto) _scheduleNext(interval);
    } catch (error) {
      if (_disposed) return;
      _failures++;
      lastError.value = '$error';
      phase.value = PcHubAutoSyncPhase.retrying;
      try {
        await _outbox.add(await _pendingUids());
      } catch (_) {
        // 记录队列失败不影响重试安排。
      }
      if (_disposed) return;
      // 手动模式不自动重试，等待用户下次手动 / 强制同步。
      if (_mode == PcHubSyncMode.auto) _scheduleNext(_backoff());
    } finally {
      _syncing = false;
      if (_queued) {
        _queued = false;
        if (!_disposed) unawaited(syncNow());
      }
    }
  }

  Duration _backoff() {
    final int shift = (_failures - 1).clamp(0, 6);
    final Duration delay = retryBase * (1 << shift);
    return delay > retryMax ? retryMax : delay;
  }

  void _scheduleNext(Duration delay) {
    _timer?.cancel();
    _timer = Timer(delay, () => unawaited(syncNow()));
  }

  Future<void> _stopLive() async {
    final PcHubLiveSync? live = _live;
    _live = null;
    liveStatus.value = PcHubLiveStatus.stopped;
    _liveTimer?.cancel();
    _liveTimer = null;
    if (live == null) return;
    live.status.removeListener(_onLiveStatusChanged);
    await live.dispose();
  }

  /// 停止自动同步并释放资源（进程退出 / 测试清理）。
  Future<void> stop() async {
    if (_disposed) return;
    _started = false;
    _timer?.cancel();
    _timer = null;
    await _stopLive();
    phase.value = PcHubAutoSyncPhase.idle;
  }

  Future<void> dispose() async {
    if (_disposed) return;
    await stop();
    _disposed = true;
    phase.dispose();
    liveStatus.dispose();
    lastError.dispose();
    lastSyncedAt.dispose();
  }
}
