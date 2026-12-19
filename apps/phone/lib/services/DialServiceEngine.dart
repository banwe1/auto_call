import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../viewmodels/BatchProvider.dart';
import '../viewmodels/CallStatsProvider.dart';
import '../viewmodels/Customer.dart';
import '../viewmodels/CustomerProvider.dart';
import 'BatchService.dart';
import 'DialChannel.dart';
import 'DialStatsStore.dart';
import 'NumberMeta.dart';

/// 拨号运行状态（镜像原生前台服务）
class DialRuntime {
  const DialRuntime({
    this.running = false,
    this.paused = false,
    this.index = 0,
    this.total = 0,
    this.phone,
    this.status = '空闲',
    this.connected = 0,
    this.reminder = false,
    this.countdown = 0,
    this.phase = 'idle',
    this.nextPhone,
    this.lastResult,
  });

  final bool running;
  final bool paused;
  final int index;
  final int total;
  final String? phone;
  final String status;
  final int connected;

  /// 因「拨打个数提醒」而暂停（需用户在弹窗里确认继续）
  final bool reminder;

  /// 倒计时剩余秒数（仅 phase == countdown 时有意义）
  final int countdown;

  /// 运行阶段：idle / dialing / talking / countdown / waiting_app / paused / reminder
  final String phase;

  /// 下一个待拨号码（运行页「下一个」预览）
  final String? nextPhone;

  /// 最近一次通话结果（运行页头部「已接通/未接通」）
  final DialResult? lastResult;

  /// 兼容旧字段名
  String? get currentPhone => phone;

  bool get active => running || total > 0;
}

/// 拨号控制器：启动/暂停/停止原生服务，并把结果回写到批次统计
class DialServiceEngine extends StateNotifier<DialRuntime> {
  DialServiceEngine(this._ref) : super(const DialRuntime()) {
    _subscription = DialChannel.dialStatus().listen(_onStatus);
    syncNow();
  }

  final Ref _ref;
  StreamSubscription<DialStatusEvent>? _subscription;
  String? _batchId;

  /// 旧版原生（lastResult 无 seq）时按号码去重
  String? _lastHandledPhone;

  /// 原生 lastResult 的自增序号，用于区分同一号码的多次拨打
  int _lastHandledSeq = 0;

  /// 当前批次号码缓存：phone -> Customer，拨号结束后回写号码级状态
  final Map<String, Customer> _batchCustomers = <String, Customer>{};

  Future<void> syncNow() async {
    try {
      // App 重启后仍能从原生侧的活跃批次继续回写号码状态
      _batchId ??=
          (await SharedPreferences.getInstance()).getString('active_batch_id');
      final DialStatusEvent event = await DialChannel.getAutoDialStatus();
      _onStatus(event, updateCounters: false);
    } catch (_) {
      // 原生不可用时忽略
    }
  }

  /// 启动自动连拨。返回 false 表示已有其它批次在拨号、本次启动被拒绝。
  Future<bool> start({
    required DialBatch batch,
    required List<String> phones,
  }) async {
    // 过滤空号码，避免把空串送进原生队列后触发兜底拨号意图。
    final List<String> queue = phones
        .map((String phone) => phone.trim())
        .where((String phone) => phone.isNotEmpty)
        .toList(growable: false);
    if (queue.isEmpty) return false;
    // 安全修复（Aikido Deep Review #9，medium）：批次运行中不允许被别的批次（含
    // 客户详情页的单客户拨号）覆盖原生队列，否则进度与结果会记到错误批次
    if (!canStartBatch(
      running: state.running,
      activeBatchId: _batchId,
      batchId: batch.id,
    )) {
      return false;
    }
    _batchId = batch.id;
    _lastHandledPhone = null;
    _lastHandledSeq = 0;
    _batchCustomers.clear();
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString('active_batch_id', batch.id);
    // 原生侧写拨号记录时用于标注批次名
    await prefs.setString('active_batch_name', batch.name);
    await _loadBatchCustomers(batch.id);
    await DialChannel.startAutoDial(queue);
    return true;
  }

  /// 是否允许启动该批次：运行中且属于其它批次时拒绝（安全修复 Deep Review #9）
  static bool canStartBatch({
    required bool running,
    required String? activeBatchId,
    required String batchId,
  }) {
    if (!running) return true;
    if (activeBatchId == null) return true;
    return activeBatchId == batchId;
  }

  /// 载入批次号码，用于拨号结束后回写「已拨打 / 是否接通 / 时长 / 时间」
  Future<void> _loadBatchCustomers(String batchId) async {
    try {
      final List<Customer> list = await _ref
          .read(customerListProvider.notifier)
          .customersOfBatch(batchId);
      _batchCustomers
        ..clear()
        ..addEntries(
          list.map((Customer e) => MapEntry<String, Customer>(e.phone, e)),
        );
    } catch (_) {
      // 读取失败时跳过回写
    }
  }

  Future<void> pause() => DialChannel.pauseAutoDial();

  Future<void> resume() => DialChannel.resumeAutoDial();

  /// 下一个：通话中挂断当前；倒计时中直接跳过下一个号码
  Future<void> skipNext() => DialChannel.skipNext();

  /// 重拨当前号码
  Future<void> redial() => DialChannel.redial();

  Future<void> stop() => DialChannel.stopAutoDial();

  void _onStatus(DialStatusEvent event, {bool updateCounters = true}) {
    state = DialRuntime(
      running: event.running,
      paused: event.paused,
      index: event.index,
      total: event.total,
      phone: event.phone,
      status: event.status,
      connected: event.connected,
      reminder: event.reminder,
      countdown: event.countdown,
      phase: event.phase,
      nextPhone: event.nextPhone,
      lastResult: event.lastResult,
    );

    final DialResult? result = event.lastResult;
    if (!updateCounters || result == null || result.phone.isEmpty) return;
    if (!shouldApplyDialResult(
      result,
      lastSeq: _lastHandledSeq,
      lastPhone: _lastHandledPhone,
    )) {
      return;
    }
    if (result.seq > 0) {
      _lastHandledSeq = result.seq;
    } else {
      _lastHandledPhone = result.phone;
    }

    unawaited(_applyResult(result));
  }

  /// 拨号结果落库：批次计数 + 当日统计 + 号码级状态（已拨打/接通/时长/时间）
  Future<void> _applyResult(DialResult result) async {
    final String? batchId = _batchId;
    if (batchId == null) return;

    _ref.read(batchProvider.notifier).updateCounters(
          batchId,
          dialedDelta: 1,
          connectedDelta: result.connected ? 1 : 0,
        );

    final CallStatsController stats = _ref.read(callStatsProvider.notifier);
    stats.addDialed();
    if (result.connected) stats.addConnected();
    _ref.invalidate(dialStatsProvider);

    try {
      if (_batchCustomers.isEmpty) await _loadBatchCustomers(batchId);
      final Customer? customer = _batchCustomers[result.phone];
      if (customer == null) return;
      final storage = _ref.read(storageServiceProvider);
      final DateTime dialedAt = DateTime.now();
      NumberMeta.recordDialResult(
        customer,
        connected: result.connected,
        durationSec: result.durationSec,
        dialedAt: dialedAt,
      );
      NumberMeta.prepareForSave(customer);
      await storage.updateCustomers(<Customer>[customer]);

      // 批量任务生成的电话1/电话2号码记录，通过 contactUid 回写原客户；
      // 旧数据没有 contactUid 时回退 profileId。
      Customer? profile;
      final String contactUid = NumberMeta.contactUidOf(customer);
      if (contactUid.isNotEmpty) {
        profile = await storage.getCustomerByUid(contactUid);
      }
      if (profile == null) {
        final int? profileId = int.tryParse(NumberMeta.profileIdOf(customer));
        if (profileId != null) {
          profile = await storage.getCustomerById(profileId);
        }
      }
      if (profile == null) return;
      NumberMeta.recordDialResult(
        profile,
        connected: result.connected,
        durationSec: result.durationSec,
        dialedAt: dialedAt,
      );
      NumberMeta.prepareForSave(profile);
      await storage.updateCustomers(<Customer>[profile]);
    } catch (_) {
      // 回写失败不影响拨号流程
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}

final dialEngineProvider =
    StateNotifierProvider<DialServiceEngine, DialRuntime>(
  (Ref ref) => DialServiceEngine(ref),
);

/// 拨号结果是否需要落库。
///
/// 安全修复（Aikido Deep Review #6，medium）：原生 lastResult 现在带自增
/// [DialResult.seq]，同一号码在批次里出现多次时每一次结果都会被计数；
/// 只有旧版原生（无 seq）才退回按号码去重。
bool shouldApplyDialResult(
  DialResult result, {
  required int lastSeq,
  required String? lastPhone,
}) {
  if (result.seq > 0) return result.seq != lastSeq;
  return result.phone != lastPhone;
}
