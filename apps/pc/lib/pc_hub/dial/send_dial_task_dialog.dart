import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:material_ui/material_ui.dart';

/// 发送拨号任务前的选择结果。
class SendDialTaskDecision {
  const SendDialTaskDecision({
    required this.deviceIds,
    required this.batchName,
    required this.autoStart,
  });

  final Set<String> deviceIds;
  final String batchName;

  /// true = 立即拨号；false = 只生成批次，等待手动开始。
  final bool autoStart;
}

/// PC 下发拨号任务对话框：选手机、填批次名、选立即拨号或只生成批次。
class SendDialTaskDialog extends StatefulWidget {
  const SendDialTaskDialog({
    super.key,
    required this.devices,
    required this.deviceLabels,
    required this.validCount,
    required this.skippedCount,
    required this.initialBatchName,
  });

  final List<PcDeviceSession> devices;
  final Map<String, String> deviceLabels;
  final int validCount;
  final int skippedCount;
  final String initialBatchName;

  @override
  State<SendDialTaskDialog> createState() => _SendDialTaskDialogState();
}

class _SendDialTaskDialogState extends State<SendDialTaskDialog> {
  late final TextEditingController _batchName;
  late final Set<String> _selectedDeviceIds;
  bool _autoStart = true;

  @override
  void initState() {
    super.initState();
    _batchName = TextEditingController(text: widget.initialBatchName);
    _selectedDeviceIds = widget.devices
        .map((PcDeviceSession session) => session.deviceId)
        .toSet();
  }

  @override
  void dispose() {
    _batchName.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool allSelected =
        widget.devices.isNotEmpty &&
        _selectedDeviceIds.length == widget.devices.length;
    final String summary = widget.skippedCount > 0
        ? '将发送 ${widget.validCount} 条有效号码（已跳过 ${widget.skippedCount} 条无号码客户）'
        : '将发送 ${widget.validCount} 条有效号码';
    return AlertDialog(
      title: const Text('发送拨号任务'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(summary),
              const SizedBox(height: 12),
              TextField(
                controller: _batchName,
                decoration: const InputDecoration(
                  labelText: '批次名称',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: <Widget>[
                  const Text(
                    '发送到手机',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: widget.devices.isEmpty
                        ? null
                        : () {
                            setState(() {
                              if (allSelected) {
                                _selectedDeviceIds.clear();
                              } else {
                                _selectedDeviceIds
                                  ..clear()
                                  ..addAll(
                                    widget.devices.map(
                                      (PcDeviceSession session) =>
                                          session.deviceId,
                                    ),
                                  );
                              }
                            });
                          },
                    child: Text(allSelected ? '全不选' : '全选'),
                  ),
                ],
              ),
              if (widget.devices.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text('当前没有在线手机'),
                )
              else
                for (final PcDeviceSession session in widget.devices)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: _selectedDeviceIds.contains(session.deviceId),
                    title: Text(
                      widget.deviceLabels[session.deviceId] ??
                          (session.deviceName.trim().isEmpty
                              ? session.deviceId
                              : session.deviceName),
                    ),
                    subtitle: Text('${session.deviceId} · 在线'),
                    onChanged: (bool? value) {
                      setState(() {
                        if (value == true) {
                          _selectedDeviceIds.add(session.deviceId);
                        } else {
                          _selectedDeviceIds.remove(session.deviceId);
                        }
                      });
                    },
                  ),
              const SizedBox(height: 8),
              const Text('执行方式', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              SegmentedButton<bool>(
                segments: const <ButtonSegment<bool>>[
                  ButtonSegment<bool>(
                    value: true,
                    icon: Icon(Icons.play_arrow, size: 16),
                    label: Text('立即拨号'),
                  ),
                  ButtonSegment<bool>(
                    value: false,
                    icon: Icon(Icons.playlist_add, size: 16),
                    label: Text('只生成批次'),
                  ),
                ],
                selected: <bool>{_autoStart},
                onSelectionChanged: (Set<bool> values) {
                  if (values.isNotEmpty) {
                    setState(() => _autoStart = values.first);
                  }
                },
              ),
              const SizedBox(height: 4),
              Text(
                _autoStart ? '手机收到后立即开始拨号' : '先建立批次和号码记录，稍后手动点“继续”开始',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed:
              _selectedDeviceIds.isEmpty ||
                  _batchName.text.trim().isEmpty ||
                  widget.validCount == 0
              ? null
              : () => Navigator.of(context).pop(
                  SendDialTaskDecision(
                    deviceIds: Set<String>.of(_selectedDeviceIds),
                    batchName: _batchName.text.trim(),
                    autoStart: _autoStart,
                  ),
                ),
          child: const Text('发送'),
        ),
      ],
    );
  }
}
