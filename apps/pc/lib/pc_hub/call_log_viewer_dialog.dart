import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:material_ui/material_ui.dart';

import 'pc_hub_server.dart';

/// PC 端通话记录只读查看器。
///
/// 通话记录是"事件型"事实数据，PC 只负责展示，不提供任何编辑入口，避免在
/// 电脑上产生不真实的通话数据。数据来自 [PcHubServer.callLogs]（已落库）。
class CallLogViewerDialog extends StatefulWidget {
  const CallLogViewerDialog({super.key, required this.server});

  final PcHubServer server;

  @override
  State<CallLogViewerDialog> createState() => _CallLogViewerDialogState();
}

class _CallLogViewerDialogState extends State<CallLogViewerDialog> {
  List<CallLog> _logs = const <CallLog>[];
  String _query = '';

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() {
    setState(() => _logs = widget.server.callLogs);
  }

  static String _digitsOnly(String value) =>
      value.replaceAll(RegExp(r'[^0-9]'), '');

  List<CallLog> get _filtered {
    final String query = _digitsOnly(_query);
    if (query.isEmpty) return _logs;
    return _logs
        .where((CallLog log) => _digitsOnly(log.number).contains(query))
        .toList(growable: false);
  }

  static String formatTime(DateTime? at) {
    if (at == null) return '';
    final DateTime local = at.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  }

  static String formatDuration(int seconds) {
    final int safe = seconds < 0 ? 0 : seconds;
    return '${safe ~/ 60}:${(safe % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final List<CallLog> rows = _filtered;
    return AlertDialog(
      title: Row(
        children: <Widget>[
          const Icon(Icons.phone_in_talk_outlined, size: 20),
          const SizedBox(width: 8),
          Text('通话记录（共 ${_logs.length} 条，只读）'),
        ],
      ),
      content: SizedBox(
        width: 860,
        height: 560,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    decoration: const InputDecoration(
                      isDense: true,
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.search),
                      hintText: '按号码筛选',
                    ),
                    onChanged: (String value) => setState(() => _query = value),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: '刷新',
                  onPressed: _refresh,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const _CallLogHeaderRow(),
            const Divider(height: 1),
            Expanded(
              child: rows.isEmpty
                  ? const Center(
                      child: Text(
                        '暂无通话记录',
                        style: TextStyle(color: Color(0xFF667085)),
                      ),
                    )
                  : ListView.separated(
                      itemCount: rows.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (BuildContext ctx, int index) =>
                          _CallLogRowView(log: rows[index]),
                    ),
            ),
          ],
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
}

class _CallLogHeaderRow extends StatelessWidget {
  const _CallLogHeaderRow();

  @override
  Widget build(BuildContext context) {
    const TextStyle style = TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: Color(0xFF667085),
    );
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      child: Row(
        children: <Widget>[
          SizedBox(width: 150, child: Text('时间', style: style)),
          Expanded(child: Text('号码', style: style)),
          SizedBox(width: 70, child: Text('接通', style: style)),
          SizedBox(width: 70, child: Text('通话时长', style: style)),
          SizedBox(width: 160, child: Text('批次', style: style)),
          SizedBox(width: 70, child: Text('来源', style: style)),
        ],
      ),
    );
  }
}

class _CallLogRowView extends StatelessWidget {
  const _CallLogRowView({required this.log});

  final CallLog log;

  @override
  Widget build(BuildContext context) {
    final String time = _CallLogViewerDialogState.formatTime(log.dialedAt);
    final String duration = _CallLogViewerDialogState.formatDuration(
      log.durationSec,
    );
    final String origin = log.origin == 'pc' ? '电脑补录' : '手机';
    final String source = log.source == 'manual' ? '手动' : '自动';
    final TextStyle style = TextStyle(
      fontSize: 13,
      color: log.voided ? const Color(0xFF98A2B3) : const Color(0xFF1D2939),
      decoration: log.voided ? TextDecoration.lineThrough : null,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      child: Row(
        children: <Widget>[
          SizedBox(width: 150, child: Text(time, style: style)),
          Expanded(child: Text(log.number, style: style)),
          SizedBox(
            width: 70,
            child: Text(log.connected ? '已接通' : '未接通', style: style),
          ),
          SizedBox(width: 70, child: Text(duration, style: style)),
          SizedBox(
            width: 160,
            child: Text(
              log.batchName,
              style: style,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          SizedBox(width: 70, child: Text('$origin/$source', style: style)),
        ],
      ),
    );
  }
}
