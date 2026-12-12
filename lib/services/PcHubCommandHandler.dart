import 'dart:async';

import 'package:auto_call_contract/auto_call_contract.dart' as contract;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../viewmodels/BatchProvider.dart';
import '../viewmodels/Customer.dart';
import '../viewmodels/CustomerProvider.dart';
import 'BatchService.dart';
import 'DialServiceEngine.dart';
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

  /// 建批次 → 关联本机联系人 → 启动拨号引擎 → 回 ack。
  Future<void> _onDialTask(contract.DialTask task) async {
    _taskId = task.taskId;
    final dynamic storage = _ref.read(storageServiceProvider);
    final List<Customer> customers = <Customer>[];
    for (final contract.DialTaskItem item in task.items) {
      if (item.uid.isEmpty) continue;
      final Customer? customer = await storage.getCustomerByUid(item.uid);
      if (customer != null) customers.add(customer);
    }
    if (customers.isEmpty) {
      _sendAck(task.taskId, accepted: false, reason: '本机找不到对应联系人');
      return;
    }
    final String batchName =
        task.batchName.trim().isEmpty ? 'PC 下发任务' : task.batchName;
    final DialBatch batch = await _ref
        .read(batchProvider.notifier)
        .create(name: batchName, total: customers.length);
    _batchId = batch.id;
    for (final Customer customer in customers) {
      NumberMeta.setBatch(customer, batch.id, batchName: batch.name);
      NumberMeta.prepareForSave(customer);
    }
    await storage.updateCustomers(customers);
    final bool started = await _ref.read(dialEngineProvider.notifier).start(
          batch: batch,
          phones:
              customers.map((Customer c) => c.phone).toList(growable: false),
        );
    _sendAck(
      task.taskId,
      accepted: started,
      reason: started ? '' : '已有其它批次在拨号',
    );
    if (started) _startStatusTimer();
  }

  Future<void> _onControl(contract.DialControl control) async {
    final DialServiceEngine engine = _ref.read(dialEngineProvider.notifier);
    if (control.action == 'pause') {
      await engine.pause();
    } else if (control.action == 'resume') {
      await engine.resume();
    } else if (control.action == 'stop') {
      await engine.stop();
      _statusTimer?.cancel();
      _statusTimer = null;
    }
    _sendStatus();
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
      const Duration(seconds: 2),
      (Timer _) => _sendStatus(),
    );
  }

  void _sendStatus() {
    final DialRuntime runtime = _ref.read(dialEngineProvider);
    final last = runtime.lastResult;
    _send(<String, dynamic>{
      'type': contract.SyncProtocol.msgDialStatus,
      ...contract.DialStatus(
        taskId: _taskId ?? '',
        batchId: _batchId ?? '',
        running: runtime.running,
        paused: runtime.paused,
        index: runtime.index,
        total: runtime.total,
        phase: runtime.phase,
        lastPhone: runtime.phone ?? '',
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
    if (!runtime.running && runtime.total > 0) {
      _statusTimer?.cancel();
      _statusTimer = null;
    }
  }
}
