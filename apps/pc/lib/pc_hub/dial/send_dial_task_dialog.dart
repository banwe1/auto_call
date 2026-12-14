import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/dial/dial_selection.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:flutter/services.dart'
    show FilteringTextInputFormatter, TextInputFormatter;
import 'package:material_ui/material_ui.dart';

/// 发送拨号任务前的选择结果。
class SendDialTaskDecision {
  const SendDialTaskDecision({
    required this.deviceIds,
    required this.batchName,
    required this.autoStart,
    required this.items,
    required this.targetCount,
  });

  final Set<String> deviceIds;
  final String batchName;

  /// true = 立即拨号；false = 只生成批次，等待手动开始。
  final bool autoStart;

  /// 用户在预览里最终保留的号码（可能已删减）。
  final List<DialTaskItem> items;

  /// 本次取号数量 N（智能模式用；手动模式为实际号码数）。
  final int targetCount;
}

/// PC 下发拨号任务对话框 v2：
/// 预览号码（可逐条删除、自动补位）→ 选手机 → 填批次名 → 发送。
class SendDialTaskDialog extends StatefulWidget {
  const SendDialTaskDialog({
    super.key,
    required this.devices,
    required this.deviceLabels,
    required this.sourceContacts,
    required this.smartMode,
    required this.initialBatchName,
    this.initialTargetCount = 10,
    this.initialAutoStart = true,
    this.initialDeviceIds = const <String>[],
  });

  final List<PcDeviceSession> devices;
  final Map<String, String> deviceLabels;

  /// 已按“从上到下”顺序排列的候选客户（智能模式=当前页签顺序；
  /// 手动模式=所选客户顺序）。
  final List<CustomerContact> sourceContacts;
  final bool smartMode;
  final String initialBatchName;
  final int initialTargetCount;
  final bool initialAutoStart;
  final List<String> initialDeviceIds;

  @override
  State<SendDialTaskDialog> createState() => _SendDialTaskDialogState();
}

class _SendDialTaskDialogState extends State<SendDialTaskDialog> {
  late final TextEditingController _batchName;
  late final TextEditingController _targetInput;
  late DialSelectionPlan _plan;
  late final Set<String> _selectedDeviceIds;
  late bool _autoStart;

  int get _target =>
      (int.tryParse(_targetInput.text.trim()) ?? 10).clamp(1, 999);

  @override
  void initState() {
    super.initState();
    _batchName = TextEditingController(text: widget.initialBatchName);
    final int target = widget.initialTargetCount.clamp(1, 999);
    _targetInput = TextEditingController(text: '$target');
    _plan = widget.smartMode
        ? DialSelectionPlan.smart(widget.sourceContacts, target)
        : DialSelectionPlan.manual(widget.sourceContacts);
    _autoStart = widget.initialAutoStart;
    final Set<String> available = widget.devices
        .map((PcDeviceSession session) => session.deviceId)
        .toSet();
    final Set<String> wanted = widget.initialDeviceIds
        .where(available.contains)
        .toSet();
    _selectedDeviceIds = wanted.isEmpty ? available : wanted;
  }

  @override
  void dispose() {
    _batchName.dispose();
    _targetInput.dispose();
    super.dispose();
  }

  void _rebuildPlan() {
    if (!widget.smartMode) return;
    setState(() {
      _plan = DialSelectionPlan.smart(widget.sourceContacts, _target);
    });
  }

  void _deleteAt(int index) {
    setState(() => _plan.removeAt(index));
  }

  @override
  Widget build(BuildContext context) {
    final bool allSelected =
        widget.devices.isNotEmpty &&
        _selectedDeviceIds.length == widget.devices.length;
    final int activeCount = _plan.activeCount;
    return AlertDialog(
      title: const Text('发送拨号任务'),
      content: SizedBox(
        width: 760,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (widget.smartMode) _smartBanner(),
              if (widget.smartMode)
                Row(
                  children: <Widget>[
                    const Text(
                      '取号数量',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 88,
                      child: TextField(
                        key: const ValueKey<String>('dial-target-input'),
                        controller: _targetInput,
                        keyboardType: TextInputType.number,
                        inputFormatters: <TextInputFormatter>[
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(
                          isDense: true,
                          border: OutlineInputBorder(),
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 10,
                          ),
                        ),
                        onChanged: (_) => _rebuildPlan(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Text('个'),
                    const Spacer(),
                    Text(
                      '本次发送 $activeCount 条 · 备用 ${_plan.reserveCount} 条',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF475467),
                      ),
                    ),
                  ],
                )
              else
                Row(
                  children: <Widget>[
                    Text(
                      '手动选号 · 已选 ${widget.sourceContacts.length} 个客户',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const Spacer(),
                    Text(
                      '本次发送 $activeCount 条',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF475467),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 10),
              _previewTable(),
              const SizedBox(height: 14),
              TextField(
                controller: _batchName,
                decoration: const InputDecoration(
                  labelText: '批次名称',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 14),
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
          key: const ValueKey<String>('dial-send-button'),
          onPressed:
              _selectedDeviceIds.isEmpty ||
                  _batchName.text.trim().isEmpty ||
                  activeCount == 0
              ? null
              : () => Navigator.of(context).pop(
                  SendDialTaskDecision(
                    deviceIds: Set<String>.of(_selectedDeviceIds),
                    batchName: _batchName.text.trim(),
                    autoStart: _autoStart,
                    items: _plan.toItems(),
                    targetCount: widget.smartMode ? _target : activeCount,
                  ),
                ),
          child: const Text('发送'),
        ),
      ],
    );
  }

  Widget _smartBanner() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7CC),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFFF2E3A0)),
      ),
      child: Text(
        '未手动勾选，已按当前分页从上往下带出前 $_target 个有效号码，'
        '可删除不想拨打的号码',
        style: const TextStyle(fontSize: 12.5, color: Color(0xFF8A6D00)),
      ),
    );
  }

  Widget _previewTable() {
    final List<DialCandidate> rows = _plan.active;
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFFD0D5DD)),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        children: <Widget>[
          Container(
            color: const Color(0xFFEEF3FA),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: const Row(
              children: <Widget>[
                SizedBox(width: 40, child: Text('序号', style: _headerStyle)),
                Expanded(flex: 2, child: Text('姓名', style: _headerStyle)),
                Expanded(flex: 3, child: Text('号码', style: _headerStyle)),
                SizedBox(width: 72, child: Text('来源', style: _headerStyle)),
                SizedBox(width: 40),
              ],
            ),
          ),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Text('没有可发送的有效号码'),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: rows.length,
                itemBuilder: (BuildContext context, int index) {
                  final DialCandidate row = rows[index];
                  return Container(
                    key: ValueKey<String>('dial-preview-row-$index'),
                    decoration: const BoxDecoration(
                      border: Border(
                        top: BorderSide(color: Color(0xFFF0F2F5)),
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Row(
                      children: <Widget>[
                        SizedBox(width: 40, child: Text('${index + 1}')),
                        Expanded(flex: 2, child: Text(row.name)),
                        Expanded(flex: 3, child: Text(row.phone)),
                        SizedBox(width: 72, child: Text(row.sourceLabel)),
                        SizedBox(
                          width: 40,
                          child: IconButton(
                            key: ValueKey<String>(
                              'dial-preview-delete-$index',
                            ),
                            tooltip: '删除该号码',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                            icon: const Icon(
                              Icons.close,
                              size: 16,
                              color: Color(0xFFB42318),
                            ),
                            onPressed: () => _deleteAt(index),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

const TextStyle _headerStyle = TextStyle(
  fontSize: 12.5,
  fontWeight: FontWeight.w700,
  color: Color(0xFF1F2329),
);

