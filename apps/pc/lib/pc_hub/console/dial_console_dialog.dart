import 'dart:async';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// PC 端双页拨号控制台（任务书 §9.1 / [增量 40]）。
///
/// - 「立即自动拨号」页：输入号码草稿 → 预览（可删号/复制/单拨）→ 立即拨号；
/// - 「待启动批次」页：选择手机本地批次 → 装载为待启动（PENDING_START）→ 启动/控制。
///
/// 与 WPS 控制台共用同一个 [ConsoleController]（`server.console`），因此两端 1 秒内
/// 通过 revision 互相同步。界面直接进程内调用，无需走本机回环 HTTP。
class DialConsoleDialog extends StatefulWidget {
  const DialConsoleDialog({
    super.key,
    required this.server,
    this.initialPage = ConsoleApi.pageDirect,
  });

  final PcHubServer server;
  final String initialPage;

  @override
  State<DialConsoleDialog> createState() => _DialConsoleDialogState();
}

class _DialConsoleDialogState extends State<DialConsoleDialog> {
  late String _page;
  final TextEditingController _numbers = TextEditingController();
  final TextEditingController _per = TextEditingController(text: '10');
  final TextEditingController _rounds = TextEditingController(text: '1');
  final TextEditingController _interval = TextEditingController(text: '15');
  final TextEditingController _total = TextEditingController(text: '0');
  String _simDirect = 'auto';
  String _simTask = 'auto';
  String _taskBatchId = '';
  String _message = '';
  bool _messageIsError = false;
  Timer? _timer;
  bool _booted = false;

  @override
  void initState() {
    super.initState();
    _page = widget.initialPage == ConsoleApi.pageTask
        ? ConsoleApi.pageTask
        : ConsoleApi.pageDirect;
    // 控制台版本一变立即重绘（进程内，无网络，≈0ms）。
    widget.server.console.addRevisionListener(_onConsoleChanged);
    // 保留 1 秒定时器兜底：倒计时/进度这类整秒变化也能刷新。
    _timer = Timer.periodic(const Duration(seconds: 1), (Timer _) {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  void _onConsoleChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.server.console.removeRevisionListener(_onConsoleChanged);
    _timer?.cancel();
    _numbers.dispose();
    _per.dispose();
    _rounds.dispose();
    _interval.dispose();
    _total.dispose();
    super.dispose();
  }

  ConsoleState get _snap => widget.server.console.snapshot();

  List<Map<String, dynamic>> _onlineDevices() => _snap.devices
      .where((Map<String, dynamic> d) => d['online'] == true)
      .toList(growable: false);

  List<String> _selectedIds(ConsoleState snap, String page) {
    final Map<String, dynamic> sub = page == ConsoleApi.pageTask
        ? snap.task
        : snap.direct;
    final Object? raw = sub['selectedDeviceIds'];
    if (raw is List) {
      return raw
          .map((Object? e) => '${e ?? ''}')
          .where((String s) => s.isNotEmpty)
          .toList();
    }
    return const <String>[];
  }

  void _bootstrap() {
    final ConsoleState snap = _snap;
    final List<String> onlineIds = snap.devices
        .where((Map<String, dynamic> d) => d['online'] == true)
        .map((Map<String, dynamic> d) => '${d['deviceId'] ?? ''}')
        .where((String s) => s.isNotEmpty)
        .toList(growable: false);

    if (_selectedIds(snap, ConsoleApi.pageDirect).isEmpty) {
      widget.server.console.handleAction(<String, dynamic>{
        'action': ConsoleApi.actionSelectDevices,
        'page': ConsoleApi.pageDirect,
        'deviceIds': onlineIds,
      });
    }
    if (_selectedIds(snap, ConsoleApi.pageTask).isEmpty) {
      widget.server.console.handleAction(<String, dynamic>{
        'action': ConsoleApi.actionSelectDevices,
        'page': ConsoleApi.pageTask,
        'deviceIds': onlineIds,
      });
    }

    final Object? draft = snap.direct['draftNumbers'];
    if (draft is List) {
      _numbers.text = draft.map((Object? e) => '${e ?? ''}').join('\n');
    }
    _applyLimitsToFields(snap.direct);
    _simDirect = '${snap.direct['simStrategy'] ?? 'auto'}';
    _simTask = '${snap.task['simStrategy'] ?? 'auto'}';
    _taskBatchId = '${snap.task['selectedBatchId'] ?? ''}';

    _booted = true;
    _refreshBatches(silent: true);
    if (mounted) setState(() {});
  }

  void _applyLimitsToFields(Map<String, dynamic> sub) {
    final Object? raw = sub['limits'];
    if (raw is Map) {
      _per.text = '${raw['perPhoneLimit'] ?? 10}';
      _rounds.text = '${raw['roundsPerPhone'] ?? 1}';
      _interval.text = '${raw['intervalSec'] ?? 15}';
      _total.text = '${raw['totalLimit'] ?? 0}';
    }
  }

  int _reqSeq = 0;

  /// 每次用户发起动作生成一个幂等请求号；传输层重试时应复用同一号以触发服务端去重。
  String _newRequestId(String prefix) =>
      'pc_${prefix}_${DateTime.now().microsecondsSinceEpoch}_${_reqSeq++}';

  ConsoleActionResult _dispatch(
    Map<String, dynamic> body, {
    bool quiet = false,
  }) {
    final ConsoleActionResult r = widget.server.console.handleAction(body);
    if (mounted) {
      setState(() {
        if (!r.success) {
          _message = '${r.code}：${r.message}';
          _messageIsError = true;
        } else if (!quiet) {
          _message = '';
          _messageIsError = false;
        }
      });
    }
    return r;
  }

  void _refreshBatches({bool silent = false}) {
    final List<String> ids = _selectedIds(_snap, ConsoleApi.pageTask);
    if (ids.isEmpty) return;
    _dispatch(<String, dynamic>{
      'action': ConsoleApi.actionRefreshBatch,
      'page': ConsoleApi.pageTask,
      'deviceIds': ids,
    }, quiet: silent);
  }

  void _pushLimitsAndSim(String page) {
    _dispatch(<String, dynamic>{
      'action': ConsoleApi.actionSetLimits,
      'page': page,
      'perPhoneLimit': int.tryParse(_per.text.trim()) ?? 10,
      'roundsPerPhone': int.tryParse(_rounds.text.trim()) ?? 1,
      'intervalSec': int.tryParse(_interval.text.trim()) ?? 15,
      'totalLimit': int.tryParse(_total.text.trim()) ?? 0,
    }, quiet: true);
  }

  void _toggleDevice(String page, String deviceId, bool selected) {
    final Set<String> next = _selectedIds(_snap, page).toSet();
    if (selected) {
      next.add(deviceId);
    } else {
      next.remove(deviceId);
    }
    _dispatch(<String, dynamic>{
      'action': ConsoleApi.actionSelectDevices,
      'page': page,
      'deviceIds': next.toList(),
    });
    if (page == ConsoleApi.pageTask) _refreshBatches(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    final ConsoleState snap = _snap;
    final int online = _onlineDevices().length;
    return AlertDialog(
      title: Row(
        children: <Widget>[
          const Icon(Icons.support_agent, size: 22),
          const SizedBox(width: 8),
          const Text('拨号控制台'),
          const Spacer(),
          Text(
            'revision ${snap.revision} · 在线 $online',
            style: const TextStyle(fontSize: 12, color: Color(0xFF667085)),
          ),
        ],
      ),
      content: SizedBox(
        width: 940,
        height: 580,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SegmentedButton<String>(
              segments: const <ButtonSegment<String>>[
                ButtonSegment<String>(
                  value: ConsoleApi.pageDirect,
                  icon: Icon(Icons.bolt, size: 16),
                  label: Text('立即自动拨号'),
                ),
                ButtonSegment<String>(
                  value: ConsoleApi.pageTask,
                  icon: Icon(Icons.playlist_add_check, size: 16),
                  label: Text('待启动批次'),
                ),
              ],
              selected: <String>{_page},
              onSelectionChanged: (Set<String> values) {
                if (values.isEmpty) return;
                setState(() => _page = values.first);
                _applyLimitsToFields(
                  values.first == ConsoleApi.pageTask ? snap.task : snap.direct,
                );
                if (values.first == ConsoleApi.pageTask) {
                  _refreshBatches(silent: true);
                }
              },
            ),
            const SizedBox(height: 10),
            _deviceBar(snap),
            const SizedBox(height: 6),
            const Divider(height: 1),
            const SizedBox(height: 8),
            Expanded(
              child: _page == ConsoleApi.pageTask
                  ? _buildTaskPage(snap)
                  : _buildDirectPage(snap),
            ),
            if (!_booted)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('正在读取控制台状态…', style: TextStyle(fontSize: 12)),
              ),
            if (_message.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _message,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: _messageIsError
                        ? const Color(0xFFB42318)
                        : const Color(0xFF027A48),
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => _refreshBatches(silent: true),
          child: const Text('刷新状态'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }

  Widget _deviceBar(ConsoleState snap) {
    final List<Map<String, dynamic>> devices = _onlineDevices();
    final Set<String> selected = _selectedIds(snap, _page).toSet();
    if (devices.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 6),
        child: Text('当前没有在线手机，请先在手机端连接本机', style: TextStyle(fontSize: 12.5)),
      );
    }
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        const Text('控制手机：', style: TextStyle(fontSize: 12.5)),
        for (final Map<String, dynamic> d in devices)
          FilterChip(
            label: Text(
              '${d['alias'] ?? d['deviceId']}'
              '${d['running'] == true ? '（忙）' : (d['lastDialAccepted'] == false ? '（上次被拒）' : '')}',
              style: const TextStyle(fontSize: 12),
            ),
            selected: selected.contains('${d['deviceId']}'),
            onSelected: (bool v) => _toggleDevice(_page, '${d['deviceId']}', v),
          ),
      ],
    );
  }

  Widget _buildDirectPage(ConsoleState snap) {
    final Object? previewRaw = snap.direct['preview'];
    final Map<String, dynamic> preview = previewRaw is Map
        ? previewRaw.map(
            (Object? k, Object? v) => MapEntry<String, dynamic>('$k', v),
          )
        : <String, dynamic>{};
    final Object? rawNumbers = snap.direct['draftNumbers'];
    final List<String> numbers = rawNumbers is List
        ? rawNumbers.map((Object? e) => '${e ?? ''}').toList()
        : <String>[];
    final Object? lastRaw = snap.direct['lastResult'];
    final Map<String, dynamic>? last = lastRaw is Map
        ? lastRaw.map(
            (Object? k, Object? v) => MapEntry<String, dynamic>('$k', v),
          )
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Text(
          '号码草稿（每行一个）：',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 92,
          child: TextField(
            controller: _numbers,
            maxLines: null,
            expands: true,
            style: const TextStyle(fontFamily: 'Consolas', fontSize: 12.5),
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              isDense: true,
              contentPadding: EdgeInsets.all(8),
              hintText: '粘贴或输入要拨打的号码',
            ),
            onChanged: (String text) {
              final List<String> nums = text
                  .split(RegExp(r'\r?\n'))
                  .map((String s) => s.trim())
                  .where((String s) => s.isNotEmpty)
                  .toList(growable: false);
              _dispatch(<String, dynamic>{
                'action': ConsoleApi.actionUpdateDraftPreview,
                'numbers': nums,
              }, quiet: true);
            },
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '共 ${preview['total'] ?? numbers.length} · 无效 ${preview['invalid'] ?? 0} · 重复 ${preview['duplicates'] ?? 0}',
          style: const TextStyle(fontSize: 12, color: Color(0xFF475467)),
        ),
        const SizedBox(height: 8),
        Expanded(child: _numberList(numbers)),
        const SizedBox(height: 8),
        _paramRow(ConsoleApi.pageDirect),
        const SizedBox(height: 8),
        _primaryButton(
          label: '立即自动拨号',
          icon: Icons.bolt,
          onPressed: () => _dispatch(<String, dynamic>{
            'action': ConsoleApi.actionDirectDial,
            'page': ConsoleApi.pageDirect,
            'requestId': _newRequestId('direct'),
          }),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: _countdownControls(snap, ConsoleApi.pageDirect),
        ),
        if (last != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '最近：任务 ${last['taskId'] ?? '-'} · 号码 ${last['total'] ?? 0} 条',
              style: const TextStyle(fontSize: 12, color: Color(0xFF027A48)),
            ),
          ),
      ],
    );
  }

  Widget _numberList(List<String> numbers) {
    if (numbers.isEmpty) {
      return const Center(
        child: Text(
          '暂无号码，请在上方输入',
          style: TextStyle(fontSize: 12.5, color: Color(0xFF98A2B3)),
        ),
      );
    }
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFFD0D5DD)),
        borderRadius: BorderRadius.circular(6),
      ),
      child: ListView.builder(
        itemCount: numbers.length,
        itemBuilder: (BuildContext context, int index) {
          final String phone = numbers[index];
          return ListTile(
            dense: true,
            visualDensity: VisualDensity.compact,
            leading: Text('${index + 1}', style: const TextStyle(fontSize: 12)),
            title: Text(
              phone,
              style: const TextStyle(fontFamily: 'Consolas', fontSize: 12.5),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                IconButton(
                  tooltip: '复制',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.copy, size: 16),
                  onPressed: () async {
                    try {
                      await Clipboard.setData(ClipboardData(text: phone));
                      if (!mounted) return;
                      setState(() {
                        _message = '已复制号码：$phone';
                        _messageIsError = false;
                      });
                    } catch (_) {
                      if (!mounted) return;
                      setState(() {
                        _message = '复制失败，请手动复制';
                        _messageIsError = true;
                      });
                    }
                  },
                ),
                TextButton(
                  onPressed: () => _singleDial(phone),
                  child: const Text('单拨', style: TextStyle(fontSize: 12)),
                ),
                IconButton(
                  tooltip: '删除',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(
                    Icons.close,
                    size: 16,
                    color: Color(0xFFB42318),
                  ),
                  onPressed: () => _removeNumber(index),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _removeNumber(int index) {
    final Object? raw = _snap.direct['draftNumbers'];
    if (raw is! List || index < 0 || index >= raw.length) return;
    final List<String> nums = raw.map((Object? e) => '${e ?? ''}').toList();
    nums.removeAt(index);
    _numbers.text = nums.join('\n');
    _dispatch(<String, dynamic>{
      'action': ConsoleApi.actionUpdateDraftPreview,
      'numbers': nums,
    });
  }

  void _singleDial(String phone) {
    _dispatch(<String, dynamic>{
      'action': ConsoleApi.actionUpdateDraftPreview,
      'numbers': <String>[phone],
    }, quiet: true);
    _dispatch(<String, dynamic>{
      'action': ConsoleApi.actionDirectDial,
      'page': ConsoleApi.pageDirect,
      'requestId': _newRequestId('single'),
    });
  }

  Widget _buildTaskPage(ConsoleState snap) {
    final List<String> selIds = _selectedIds(snap, ConsoleApi.pageTask);
    final Set<String> selSet = selIds.toSet();
    final List<Map<String, dynamic>> allBatches = <Map<String, dynamic>>[];
    for (final Map<String, dynamic> d in _snap.devices) {
      if (!selSet.contains('${d['deviceId']}')) continue;
      final Object? bs = d['batches'];
      if (bs is List) {
        for (final Object? b in bs) {
          if (b is Map) {
            allBatches.add(
              b.map(
                (Object? k, Object? v) => MapEntry<String, dynamic>('$k', v),
              ),
            );
          }
        }
      }
    }
    if (_taskBatchId.isNotEmpty &&
        !allBatches.any(
          (Map<String, dynamic> b) => '${b['id']}' == _taskBatchId,
        )) {
      _taskBatchId = '';
    }
    final Object? lastRaw = snap.task['lastResult'];
    final Map<String, dynamic>? last = lastRaw is Map
        ? lastRaw.map(
            (Object? k, Object? v) => MapEntry<String, dynamic>('$k', v),
          )
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            const Text('选择批次：', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButton<String>(
                isExpanded: true,
                value: _taskBatchId.isEmpty ? null : _taskBatchId,
                hint: const Text(
                  '（请选择或点右侧刷新）',
                  style: TextStyle(fontSize: 12.5),
                ),
                items: <DropdownMenuItem<String>>[
                  for (final Map<String, dynamic> b in allBatches)
                    DropdownMenuItem<String>(
                      value: '${b['id']}',
                      child: Text(
                        '${b['name'] ?? b['id']}（${b['dialed'] ?? 0}/${b['total'] ?? 0}）',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                ],
                onChanged: (String? v) {
                  if (v == null) return;
                  setState(() => _taskBatchId = v);
                  _dispatch(<String, dynamic>{
                    'action': ConsoleApi.actionSelectBatch,
                    'batchId': v,
                  });
                },
              ),
            ),
            TextButton.icon(
              onPressed: () => _refreshBatches(),
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('刷新批次'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Expanded(child: _deviceProgress(selSet)),
        const SizedBox(height: 8),
        _paramRow(ConsoleApi.pageTask),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: <Widget>[
            _primaryButton(
              label: '发送拨号任务',
              icon: Icons.send,
              onPressed: () => _dispatch(<String, dynamic>{
                'action': ConsoleApi.actionSendDialTask,
                'page': ConsoleApi.pageTask,
                'requestId': _newRequestId('task'),
              }),
            ),
            _primaryButton(
              label: '启动',
              icon: Icons.play_arrow,
              onPressed: () => _dispatch(<String, dynamic>{
                'action': ConsoleApi.actionStartBatch,
                'page': ConsoleApi.pageTask,
                'batchId': _taskBatchId,
              }),
            ),
            ..._countdownControls(snap, ConsoleApi.pageTask),
          ],
        ),
        if (last != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '最近：${last['state'] ?? last['action'] ?? '-'}'
              ' · 批次 ${last['batchId'] ?? _taskBatchId}',
              style: const TextStyle(fontSize: 12, color: Color(0xFF027A48)),
            ),
          ),
      ],
    );
  }

  bool _anyPaused(ConsoleState snap, String page) {
    final Set<String> ids = _selectedIds(snap, page).toSet();
    for (final Map<String, dynamic> d in snap.devices) {
      if (!ids.contains('${d['deviceId']}')) continue;
      if (d['paused'] == true) return true;
    }
    return false;
  }

  /// 与手机运行页一致的四键：重拨 / 停止 / 暂停·继续 / 下一个。
  List<Widget> _countdownControls(ConsoleState snap, String page) {
    final bool paused = _anyPaused(snap, page);
    return <Widget>[
      _ctrlButton(
        label: '重拨',
        icon: Icons.refresh,
        onPressed: () => _dispatch(<String, dynamic>{
          'action': ConsoleApi.actionRetryFailed,
          'page': page,
        }),
      ),
      _ctrlButton(
        label: '停止',
        icon: Icons.stop,
        danger: true,
        onPressed: () => _dispatch(<String, dynamic>{
          'action': ConsoleApi.actionStopBatch,
          'page': page,
        }),
      ),
      _ctrlButton(
        label: paused ? '继续' : '暂停',
        icon: paused ? Icons.play_arrow : Icons.pause,
        onPressed: () => _dispatch(<String, dynamic>{
          'action': paused
              ? ConsoleApi.actionResumeBatch
              : ConsoleApi.actionPauseBatch,
          'page': page,
        }),
      ),
      _ctrlButton(
        label: '下一个',
        icon: Icons.skip_next,
        onPressed: () => _dispatch(<String, dynamic>{
          'action': ConsoleApi.actionNextNumber,
          'page': page,
        }),
      ),
    ];
  }

  Widget _ctrlButton({
    required String label,
    required IconData icon,
    required VoidCallback onPressed,
    bool danger = false,
  }) {
    final Color color = danger
        ? const Color(0xFFB42318)
        : const Color(0xFF344054);
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 16, color: color),
      label: Text(label, style: TextStyle(color: color)),
      style: OutlinedButton.styleFrom(
        side: BorderSide(
          color: danger ? const Color(0xFFB42318) : const Color(0xFFD0D5DD),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
    );
  }

  Widget _deviceProgress(Set<String> selSet) {
    final List<Map<String, dynamic>> devs = _snap.devices
        .where((Map<String, dynamic> d) => selSet.contains('${d['deviceId']}'))
        .toList(growable: false);
    if (devs.isEmpty) {
      return const Center(
        child: Text(
          '请在上方选择控制手机',
          style: TextStyle(fontSize: 12.5, color: Color(0xFF98A2B3)),
        ),
      );
    }
    return ListView.separated(
      itemCount: devs.length,
      separatorBuilder: (BuildContext _, int _) => const SizedBox(height: 6),
      itemBuilder: (BuildContext context, int index) {
        final Map<String, dynamic> d = devs[index];
        final bool running = d['running'] == true;
        final bool paused = d['paused'] == true;
        final String state = running
            ? (paused ? '已暂停' : '拨号中')
            : ((d['phase'] == 'pending') ? '待启动' : '空闲');
        final bool denied = d['lastDialAccepted'] == false && !running;
        final String denyReason = '${d['lastDialReason'] ?? ''}'.trim();
        final String denyText = denied
            ? ' · 上次被拒${denyReason.isNotEmpty ? '：$denyReason' : ''}'
            : '';
        return Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: <Widget>[
                const Icon(Icons.smartphone, size: 16),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${d['alias'] ?? d['deviceId']} · $state · '
                    '${d['index'] ?? 0}/${d['total'] ?? 0}'
                    '${(d['countdown'] ?? 0) > 0 ? ' · 倒计时 ${d['countdown']}s' : ''}'
                    '${(d['nextPhone'] ?? '').toString().isNotEmpty ? ' · 下一个 ${d['nextPhone']}' : ''}'
                    '$denyText',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _paramRow(String page) {
    final bool direct = page == ConsoleApi.pageDirect;
    final String sim = direct ? _simDirect : _simTask;
    return Wrap(
      spacing: 10,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        _smallField('单机', _per, page),
        _smallField('轮次', _rounds, page),
        _smallField('间隔秒', _interval, page),
        _smallField('总量(0=不限)', _total, page, width: 120),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Text('卡策略', style: TextStyle(fontSize: 12.5)),
            const SizedBox(width: 6),
            DropdownButton<String>(
              value: sim,
              items: const <DropdownMenuItem<String>>[
                DropdownMenuItem<String>(
                  value: 'auto',
                  child: Text('自动', style: TextStyle(fontSize: 12.5)),
                ),
                DropdownMenuItem<String>(
                  value: 'sim1',
                  child: Text('卡1', style: TextStyle(fontSize: 12.5)),
                ),
                DropdownMenuItem<String>(
                  value: 'sim2',
                  child: Text('卡2', style: TextStyle(fontSize: 12.5)),
                ),
              ],
              onChanged: (String? v) {
                if (v == null) return;
                setState(() {
                  if (direct) {
                    _simDirect = v;
                  } else {
                    _simTask = v;
                  }
                });
                _dispatch(<String, dynamic>{
                  'action': ConsoleApi.actionSetSimStrategy,
                  'page': page,
                  'simStrategy': v,
                }, quiet: true);
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget _smallField(
    String label,
    TextEditingController controller,
    String page, {
    double width = 78,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(label, style: const TextStyle(fontSize: 12.5)),
        const SizedBox(width: 4),
        SizedBox(
          width: width,
          child: TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            style: const TextStyle(fontSize: 12.5),
            decoration: const InputDecoration(
              isDense: true,
              border: OutlineInputBorder(),
              contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            ),
            onChanged: (_) => _pushLimitsAndSim(page),
          ),
        ),
      ],
    );
  }

  Widget _primaryButton({
    required String label,
    required IconData icon,
    required VoidCallback onPressed,
  }) {
    return FilledButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 16),
      label: Text(label),
    );
  }
}
