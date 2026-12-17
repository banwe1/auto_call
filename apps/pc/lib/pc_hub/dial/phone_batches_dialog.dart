import 'dart:async';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/device/pc_device_registry.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:material_ui/material_ui.dart';

/// 查看指定手机的拨号批次，并提供单机暂停 / 继续 / 停止。
class PhoneBatchesDialog extends StatefulWidget {
  const PhoneBatchesDialog({
    super.key,
    required this.server,
    required this.deviceIds,
  });

  final PcHubServer server;
  final Set<String> deviceIds;

  @override
  State<PhoneBatchesDialog> createState() => _PhoneBatchesDialogState();
}

class _PhoneBatchesDialogState extends State<PhoneBatchesDialog> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _requestBatches();
    // 手机回传是异步的；对话框打开期间轻量刷新本地快照。
    _ticker = Timer.periodic(const Duration(seconds: 1), (Timer _) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _requestBatches() {
    widget.server.requestBatchesFrom(
      widget.deviceIds,
      'pc_batches_${DateTime.now().millisecondsSinceEpoch}',
    );
  }

  void _sendControl(
    PcDeviceSession session,
    String action, {
    String batchId = '',
  }) {
    final String taskId = session.status?.taskId ?? session.lastDialTaskId;
    widget.server.sendControlTo(<String>[
      session.deviceId,
    ], DialControl(taskId: taskId, action: action, batchId: batchId));
  }

  /// 开始：有暂停/待启动任务则继续，否则选批次后按批次开始。
  Future<void> _onStart(PcDeviceSession session) async {
    final DialStatus? status = session.status;
    if (status != null && (status.paused || status.phase == 'pending')) {
      _sendControl(session, 'resume');
      return;
    }
    if (session.batches.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('该手机暂无批次，请先点右上角刷新或在手机端建立批次')),
      );
      return;
    }
    final BatchSummary? picked = await showDialog<BatchSummary>(
      context: context,
      builder: (BuildContext ctx) => SimpleDialog(
        title: const Text('选择要开始的批次'),
        children: <Widget>[
          for (final BatchSummary b in session.batches)
            SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(b),
              child: Text('${b.name}（${b.dialed}/${b.total}）'),
            ),
        ],
      ),
    );
    if (picked != null) {
      _sendControl(session, 'start_batch', batchId: picked.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<PcDeviceSession> sessions = widget.server.devices
        .where(
          (PcDeviceSession session) =>
              widget.deviceIds.contains(session.deviceId),
        )
        .toList(growable: false);
    return AlertDialog(
      title: Row(
        children: <Widget>[
          const Icon(Icons.list_alt, size: 22),
          const SizedBox(width: 8),
          const Text('手机批次'),
          const Spacer(),
          TextButton.icon(
            onPressed: _requestBatches,
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('刷新'),
          ),
        ],
      ),
      content: SizedBox(
        width: 720,
        height: MediaQuery.of(context).size.height * 0.6,
        child: sessions.isEmpty
            ? const Center(child: Text('目标手机已离线'))
            : ListView.separated(
                itemCount: sessions.length,
                separatorBuilder: (BuildContext _, int _) =>
                    const SizedBox(height: 10),
                itemBuilder: (BuildContext context, int index) {
                  return _deviceCard(sessions[index]);
                },
              ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }

  Widget _deviceCard(PcDeviceSession session) {
    final PcDeviceRecord? record = widget.server.deviceRegistry.byDeviceId(
      session.deviceId,
    );
    final String alias = record?.displayAlias ?? session.deviceName;
    final DialStatus? status = session.status;
    final String statusText = status == null
        ? '暂无进度'
        : '${status.running ? (status.paused ? '已暂停' : '拨号中') : '空闲'}'
              ' · ${status.index}/${status.total}'
              '${status.phase.trim().isEmpty ? '' : ' · ${status.phase}'}'
              '${status.countdown > 0 ? ' · 倒计时 ${status.countdown}s' : ''}'
              '${status.nextPhone.trim().isEmpty ? '' : ' · 下一个 ${status.nextPhone}'}';
    final String ackText = session.lastDialAccepted == null
        ? '尚未收到任务回执'
        : (session.lastDialAccepted == true
              ? '已接受任务'
              : '拒绝任务：${session.lastDialReason}');
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Icon(Icons.smartphone, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    alias,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Text(
                  statusText,
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              ackText,
              style: TextStyle(
                fontSize: 12,
                color: session.lastDialAccepted == false
                    ? Colors.red
                    : Colors.grey,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              children: <Widget>[
                TextButton(
                  onPressed: () => _onStart(session),
                  child: const Text('开始'),
                ),
                TextButton(
                  onPressed: () => _sendControl(session, 'pause'),
                  child: const Text('暂停'),
                ),
                TextButton(
                  onPressed: () => _sendControl(session, 'resume'),
                  child: const Text('继续'),
                ),
                TextButton(
                  onPressed: () => _sendControl(session, 'redial'),
                  child: const Text('重拨'),
                ),
                TextButton(
                  onPressed: () => _sendControl(session, 'next'),
                  child: const Text('下一个'),
                ),
                TextButton(
                  onPressed: () => _sendControl(session, 'stop'),
                  child: const Text('停止', style: TextStyle(color: Colors.red)),
                ),
              ],
            ),
            const Divider(height: 12),
            if (session.batches.isEmpty)
              const Text('尚未回传批次，请点右上角刷新')
            else
              for (final BatchSummary batch in session.batches)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          batch.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        '${batch.dialed}/${batch.total} · 接通 ${batch.connected}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
