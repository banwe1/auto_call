import 'dart:async';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_mdns.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:material_ui/material_ui.dart';

/// PC Hub 设置页：端口 / 配对码 / mDNS / 持久化状态。
///
/// 状态卡片从主界面移到这里，避免占用联系人表格的垂直空间；
/// 页面每 2 秒重读一次 [server] / [mdns] 状态，配对码变化无需手动刷新。
class PcHubSettingsPage extends StatefulWidget {
  const PcHubSettingsPage({
    super.key,
    required this.server,
    this.mdns,
    this.starting = false,
    this.startError,
  });

  final PcHubServer server;
  final PcHubMdnsBroadcaster? mdns;
  final bool starting;
  final String? startError;

  @override
  State<PcHubSettingsPage> createState() => _PcHubSettingsPageState();
}

class _PcHubSettingsPageState extends State<PcHubSettingsPage> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _statusText() {
    if (widget.startError != null) return '启动失败';
    if (widget.starting) return '启动中…';
    return widget.server.running ? '运行中' : '未运行';
  }

  Color _statusColor() {
    if (widget.startError != null) return Colors.red;
    if (widget.starting) return Colors.orange;
    return widget.server.running ? Colors.green : Colors.grey;
  }

  String _mdnsStatusText() {
    final PcHubMdnsBroadcaster? mdns = widget.mdns;
    if (mdns == null) return '未广播';
    return mdns.running ? '已广播 ${SyncProtocol.serviceType}' : '广播失败';
  }

  static String _maskToken(String token) {
    if (token.length <= 8) return '••••';
    return '${token.substring(0, 4)}…${token.substring(token.length - 4)}';
  }

  @override
  Widget build(BuildContext context) {
    final PcHubServer server = widget.server;
    final PcHubMdnsBroadcaster? mdns = widget.mdns;
    final String? persistError = server.persistenceError;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Hub 设置'),
        actions: <Widget>[
          IconButton(
            tooltip: '刷新',
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(() {}),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(Icons.circle, size: 12, color: _statusColor()),
                      const SizedBox(width: 8),
                      Text(
                        'Hub 状态：${_statusText()}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 24,
                    runSpacing: 8,
                    children: <Widget>[
                      Text(
                        '端口：${server.running ? server.port : SyncProtocol.defaultPort}',
                      ),
                      Text('记录：${server.recordCount} 条'),
                      Text('协议：v${SyncProtocol.version}'),
                      Text('mDNS：${_mdnsStatusText()}'),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SelectableText(
                    '配对码：${server.pairingCode}',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 4),
                  SelectableText('设备 Token（配对后下发）：${_maskToken(server.token)}'),
                  if (mdns?.error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'mDNS 错误：${mdns!.error}',
                        style: const TextStyle(color: Colors.orange),
                      ),
                    ),
                  if (widget.startError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        '错误：${widget.startError}',
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                  if (persistError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        '持久化错误：$persistError',
                        style: const TextStyle(color: Colors.orange),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('配对说明', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  const Text('1. 手机端与 PC 连同一局域网。'),
                  Text(
                    '2. 手机端自动发现 ${SyncProtocol.serviceType} 服务，或手动填写 PC 地址与端口。',
                  ),
                  const Text('3. 输入上方配对码完成配对，之后凭 token 同步。'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
