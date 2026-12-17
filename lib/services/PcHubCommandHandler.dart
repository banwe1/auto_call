import 'dart:async';
import 'dart:convert';

import 'package:auto_call_contract/auto_call_contract.dart' as contract;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../viewmodels/BatchProvider.dart';
import '../viewmodels/Customer.dart';
import '../viewmodels/CustomerProvider.dart';
import 'BatchService.dart';
import 'DialChannel.dart';
import 'DialServiceEngine.dart';
import 'DialTaskPlanner.dart';
import 'NumberMeta.dart';

/// 处理 PC 下发的联动命令：拨号任务 / 远程控制 / 批次查询。
///
/// [send] 负责把 ack / 进度 / 批次列表回传给 PC（即 LiveSync.sendMessage）。
class PcHubCommandHandler {
  PcHubCommandHandler({
    required Ref ref,
    required void Function(Map<String, dynamic> message) send,
  })  : _ref = ref,
        _send = send;

  final Ref _ref;
  final void Function(Map<String, dynamic> message) _send;

  String? _taskId;
  String? _batchId;
  Timer? _statusTimer;

  /// 「只生成批次」模式下等待 PC/手机手动开始的批次。
  DialBatch? _pendingBatch;
  List<String> _pendingPhones = const <String>[];

  Future<void> handle(Map<String, dynamic> message) async {
    final String type = '${message['type'] ?? ''}';
    if (type == contract.SyncProtocol.msgDialTask) {
      await _onDialTask(contract.DialTask.fromJson(message));
      return;
    }
    if (type == contract.SyncProtocol.msgDialControl) {
      await _onControl(contract.DialControl.fromJson(message));
      return;
    }
    if (type == contract.SyncProtocol.msgBatchQuery) {
      await _onBatchQuery('${message['requestId'] ?? ''}');
    }
  }

  /// 规划任务项 → 建批次 → 写任务号码记录 → 按 [contract.DialTask.autoStart]
  /// 决定立即启动还是等待开始 → 回 ack。
  Future<void> _onDialTask(contract.DialTask task) async {
    _taskId = task.taskId;
    try {
      final dynamic storage = _ref.read(storageServiceProvider);
      final List<Customer> all =
          (await storage.getAllCustomers() as List).cast<Customer>();
      final Map<String, Customer> byUid = <String, Customer>{};
      final Map<String, Customer> byPhone = <String, Customer>{};
      for (final Customer customer in all) {
        // 任务号码记录不是独立客户；跳过，避免按号码回退时关联到旧任务行。
        if (NumberMeta.isTaskNumber(customer)) continue;
        final String uid = NumberMeta.uidOf(customer);
        if (uid.isNotEmpty) byUid.putIfAbsent(uid, () => customer);
        final String phoneKey = DialTaskPlanner.phoneKey(customer.phone);
        if (phoneKey.isNotEmpty) {
          byPhone.putIfAbsent(phoneKey, () => customer);
        }
      }

      final DialTaskPlan plan = DialTaskPlanner.plan(
        task: task,
        byUid: byUid,
        byPhone: byPhone,
      );
      if (plan.isEmpty) {
        _sendAck(
          task.taskId,
          accepted: false,
          reason: '没有有效号码'
              '（空号 ${plan.skippedEmpty}，重复 ${plan.skippedDuplicate}）',
        );
        return;
      }

      final String batchName =
          task.batchName.trim().isEmpty ? 'PC 下发任务' : task.batchName.trim();
      final DialBatch batch = await _ref
          .read(batchProvider.notifier)
          .create(name: batchName, total: plan.items.length);
      _batchId = batch.id;

      final DateTime now = DateTime.now();
      final List<Customer> records = <Customer>[
        for (final DialTaskPlanItem item in plan.items)
          _buildTaskRecord(item, batch: batch, now: now),
      ];
      for (final Customer record in records) {
        NumberMeta.prepareForSave(record);
      }
      await storage.updateCustomers(records);

      final List<String> phones = records
          .map((Customer record) => record.phone)
          .toList(growable: false);
      _pendingBatch = batch;
      _pendingPhones = phones;

      if (!task.autoStart) {
        _sendAck(
          task.taskId,
          accepted: true,
          reason: '已生成批次（${records.length} 条），等待开始',
        );
        _sendStatus();
        return;
      }

      final bool permitted = await DialChannel.hasPermissions();
      if (!permitted) {
        _sendAck(
          task.taskId,
          accepted: false,
          reason: '手机未授予拨号权限，请先在手机端授权',
        );
        _sendStatus();
        return;
      }

      final bool started = await _ref.read(dialEngineProvider.notifier).start(
            batch: batch,
            phones: phones,
          );
      if (started) {
        _pendingBatch = null;
        _pendingPhones = const <String>[];
        _startStatusTimer();
      }
      _sendAck(
        task.taskId,
        accepted: started,
        reason: started ? '' : '已有其它批次在拨号',
      );
    } catch (error) {
      // 不向 PC 透出内部堆栈；具体错误留在本机日志。
      _sendAck(
        task.taskId,
        accepted: false,
        reason: '手机处理拨号任务失败：${error.runtimeType}',
      );
    }
  }

  /// 为每个任务项生成号码记录，保证批次详情页能显示号码。
  Customer _buildTaskRecord(
    DialTaskPlanItem item, {
    required DialBatch batch,
    required DateTime now,
  }) {
    final Customer? profile = item.profile;
    final Map<String, dynamic> note = <String, dynamic>{
      'batchId': batch.id,
      'batch': batch.name,
      'category': 'dial_task',
      'phoneSlot': 1,
    };

    if (profile != null) {
      final String profileUid = NumberMeta.uidOf(profile);
      final String contactUid = profileUid.isNotEmpty ? profileUid : item.uid;
      if (contactUid.isNotEmpty) note['contactUid'] = contactUid;
      if (profile.id > 0) note['profileId'] = '${profile.id}';
      final Map<String, dynamic> source = NumberMeta.raw(profile);
      for (final String key in <String>[
        'type',
        'remark',
        'contactAt',
        'intervalDays',
      ]) {
        final dynamic value = source[key];
        if (value != null) note[key] = value;
      }
    } else if (item.uid.isNotEmpty) {
      note['contactUid'] = item.uid;
    }

    final String tag =
        profile != null && profile.tag.trim().isNotEmpty ? profile.tag : '客户';
    return Customer()
      ..name = item.name
      ..phone = item.phone
      ..tag = tag
      ..rating = profile?.rating ?? 1
      ..createdAt = now
      ..note = jsonEncode(note);
  }

  Future<void> _onControl(contract.DialControl control) async {
    final DialServiceEngine engine = _ref.read(dialEngineProvider.notifier);

    // 按手机本地批次编号开始：新建本地任务，不受当前任务号约束。
    if (control.action == 'start_batch') {
      await _startBatchById(engine, control.batchId);
      _sendStatus();
      return;
    }

    // 带 taskId 的控制只作用于当前任务，避免多设备/多任务时误停。
    if (control.taskId.isNotEmpty &&
        _taskId != null &&
        _taskId!.isNotEmpty &&
        control.taskId != _taskId) {
      return;
    }

    if (control.action == 'pause') {
      await engine.pause();
    } else if (control.action == 'resume') {
      final DialRuntime runtime = _ref.read(dialEngineProvider);
      final DialBatch? pending = _pendingBatch;
      final List<String> pendingPhones = _pendingPhones;
      if (!runtime.running && pending != null && pendingPhones.isNotEmpty) {
        final bool started = await engine.start(
          batch: pending,
          phones: pendingPhones,
        );
        if (started) {
          _pendingBatch = null;
          _pendingPhones = const <String>[];
          _startStatusTimer();
        }
      } else {
        await engine.resume();
      }
    } else if (control.action == 'stop') {
      await engine.stop();
      _pendingBatch = null;
      _pendingPhones = const <String>[];
      _statusTimer?.cancel();
      _statusTimer = null;
    } else if (control.action == 'next') {
      await engine.skipNext();
    } else if (control.action == 'redial') {
      await engine.redial();
    }
    _sendStatus();
  }

  /// 按手机本地批次编号装载号码并开始拨号（供 PC / WPS「开始-选批次」）。
  Future<void> _startBatchById(
    DialServiceEngine engine,
    String batchId,
  ) async {
    if (batchId.isEmpty) return;
    // 已有任务在拨时忽略，避免互相抢占。
    if (_ref.read(dialEngineProvider).running) return;

    final List<DialBatch> batches = _ref.read(batchProvider).valueOrNull ??
        await _ref.read(batchServiceProvider).load();
    DialBatch? target;
    for (final DialBatch batch in batches) {
      if (batch.id == batchId) {
        target = batch;
        break;
      }
    }
    if (target == null) return;

    final List<Customer> list = await _ref
        .read(customerListProvider.notifier)
        .customersOfBatch(batchId);
    final List<String> phones = list
        .map((Customer customer) => customer.phone)
        .where((String phone) => phone.trim().isNotEmpty)
        .toList(growable: false);
    if (phones.isEmpty) return;

    _taskId = '';
    _batchId = batchId;
    final bool started = await engine.start(batch: target, phones: phones);
    if (started) {
      _pendingBatch = null;
      _pendingPhones = const <String>[];
      _startStatusTimer();
    }
  }

  Future<void> _onBatchQuery(String requestId) async {
    final List<DialBatch> batches = _ref.read(batchProvider).valueOrNull ??
        await _ref.read(batchServiceProvider).load();
    _send(<String, dynamic>{
      'type': contract.SyncProtocol.msgBatchList,
      'requestId': requestId,
      'batches': batches
          .map(
            (DialBatch b) => contract.BatchSummary(
              id: b.id,
              name: b.name,
              total: b.total,
              dialed: b.dialed,
              connected: b.connected,
              customer: b.customer,
              pinned: b.pinned,
              createdAt: b.createdAt,
            ).toJson(),
          )
          .toList(growable: false),
    });
  }

  void _sendAck(String taskId, {required bool accepted, String reason = ''}) {
    _send(<String, dynamic>{
      'type': contract.SyncProtocol.msgDialAck,
      'taskId': taskId,
      'accepted': accepted,
      'reason': reason,
    });
  }

  void _startStatusTimer() {
    _statusTimer?.cancel();
    _sendStatus();
    _statusTimer = Timer.periodic(
      const Duration(seconds: 1),
      (Timer _) => _sendStatus(),
    );
  }

  void _sendStatus() {
    final DialRuntime runtime = _ref.read(dialEngineProvider);
    final bool pending = _pendingBatch != null && !runtime.running;
    final last = runtime.lastResult;
    _send(<String, dynamic>{
      'type': contract.SyncProtocol.msgDialStatus,
      ...contract.DialStatus(
        taskId: _taskId ?? '',
        batchId: _batchId ?? '',
        running: runtime.running,
        paused: runtime.paused,
        index: runtime.index,
        total: pending ? _pendingPhones.length : runtime.total,
        phase: pending ? 'pending' : runtime.phase,
        lastPhone: runtime.phone ?? '',
        countdown: runtime.countdown,
        nextPhone: runtime.nextPhone ?? '',
        lastResult: last == null
            ? null
            : contract.DialResult(
                phone: last.phone,
                connected: last.connected,
                durationSec: last.durationSec,
                seq: last.seq,
              ),
      ).toJson(),
    });
    // 任务自然结束（不再运行且已有总数）时停止轮询。
    if (!runtime.running && runtime.total > 0 && _pendingBatch == null) {
      _statusTimer?.cancel();
      _statusTimer = null;
    }
  }
}
