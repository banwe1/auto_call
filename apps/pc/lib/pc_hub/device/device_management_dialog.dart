import 'dart:async';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/device/pc_device_registry.dart';
import 'package:auto_call_pc/pc_hub/device/pc_network_info.dart';
import 'package:auto_call_pc/pc_hub/device/pc_pairing_qr_panel.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:material_ui/material_ui.dart';

/// 设备管理：在线会话 + 历史设备/信任/黑名单。
class DeviceManagementDialog extends StatefulWidget {
  const DeviceManagementDialog({super.key, required this.server});

  final PcHubServer server;

  @override
  State<DeviceManagementDialog> createState() => _DeviceManagementDialogState();
}

class _DeviceManagementDialogState extends State<DeviceManagementDialog> {
  Timer? _timer;

  PcHubServer get _server => widget.server;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  List<PcDeviceRecord> get _records => _server.deviceRegistry.records;

  Future<void> _rename(PcDeviceRecord record) async {
    final TextEditingController controller = TextEditingController(
      text: record.displayAlias,
    );
    final String? value = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('重命名设备'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
          decoration: const InputDecoration(labelText: '设备名称'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null || value.isEmpty) return;
    await _server.renameDevice(record.deviceId, value);
  }

  Future<void> _confirmBlacklist(PcDeviceRecord record) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('加入黑名单'),
        content: Text(
          '将断开「${record.displayAlias}」并删除其设备令牌。之后该设备无法再连接本机，直到你解除拉黑。',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认拉黑'),
          ),
        ],
      ),
    );
    if (ok == true) await _server.addToBlacklist(record.deviceId);
  }

  Future<void> _forceSync(PcDeviceSession session) async {
    final bool sent = _server.requestDeviceSync(session.deviceId);
    if (!sent) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('设备未响应，请确认手机仍在同步页')));
      return;
    }
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已请求手机立即同步')));
    unawaited(
      Future<void>.delayed(const Duration(seconds: 8), () {
        if (!mounted) return;
        if (_server.isSyncRequestPending(session.deviceId)) {
          _server.clearSyncRequest(session.deviceId);
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('设备未响应，同步请求已超时')));
        }
      }),
    );
  }

  Future<void> _changeMode(PcDeviceRecord record, String mode) async {
    final bool ok = await _server.setDeviceSyncMode(record.deviceId, mode);
    if (!ok || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          mode == SyncProtocol.syncModeAuto ? '已切换为自动同步' : '已切换为手动同步',
        ),
      ),
    );
  }

  Widget _buildModeMenu(PcDeviceRecord record) {
    final bool auto = record.syncMode == SyncProtocol.syncModeAuto;
    return PopupMenuButton<String>(
      tooltip: '同步模式',
      initialValue: record.syncMode,
      onSelected: (String mode) => unawaited(_changeMode(record, mode)),
      itemBuilder: (BuildContext _) => const <PopupMenuEntry<String>>[
        PopupMenuItem<String>(
          value: SyncProtocol.syncModeAuto,
          child: Text('自动同步'),
        ),
        PopupMenuItem<String>(
          value: SyncProtocol.syncModeManual,
          child: Text('手动同步'),
        ),
      ],
      child: Chip(
        label: Text(auto ? '自动' : '手动'),
        visualDensity: VisualDensity.compact,
      ),
    );
  }

  Future<void> _reconnect(PcDeviceRecord record) async {
    final bool online = await _server.refreshDeviceSession(record.deviceId);
    if (!mounted) return;
    if (online) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已刷新「${record.displayAlias}」的在线会话')),
      );
      return;
    }
    final String? lanIp = await localIpv4();
    if (!mounted) return;
    final String payload = PairingPayload(
      serverId: _server.serverId,
      name: _server.serverName,
      host: lanIp ?? '127.0.0.1',
      port: _server.port,
      code: _server.pairingCode,
    ).encode();
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('设备当前离线'),
        content: SizedBox(
          width: 520,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              PcPairingQrPanel(payload: payload, size: 148),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('无法由 PC 主动唤醒手机。请让「${record.displayAlias}」重新连接：'),
                    const SizedBox(height: 8),
                    const Text('① 用手机同步页扫码上方二维码'),
                    const Text('② 首次连接请在电脑端点击「同意并信任」'),
                    const Text('③ 也可手动填写 IP 与 6 位配对码'),
                    const SizedBox(height: 8),
                    Text(
                      lanIp == null ? '未检测到局域网 IPv4，请检查网络连接' : '局域网 IP：$lanIp',
                      style: TextStyle(
                        color: lanIp == null ? Colors.orange : Colors.grey,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  Future<void> _delete(PcDeviceRecord record) async {
    final bool ok = await _server.removeDeviceRecord(record.deviceId);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ok ? '已删除设备记录' : '在线设备或黑名单设备不能直接删除')),
    );
  }

  Future<void> _confirmRemoteWipe(
    PcDeviceRecord record, {
    required bool online,
  }) async {
    final TextEditingController controller = TextEditingController();
    bool pullFirst = false;
    String? error;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setDialogState) {
          return AlertDialog(
            title: Text('远程擦除「${record.displayAlias}」'),
            content: SizedBox(
              width: 560,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    '将清除手机端本地业务数据库、未上传队列、临时缓存和本地配对 Token；'
                    '不会删除电脑端汇总数据库。擦除后该手机必须重新配对才能同步，操作不可恢复。',
                  ),
                  const SizedBox(height: 12),
                  if (online)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: pullFirst,
                      onChanged: (bool? value) =>
                          setDialogState(() => pullFirst = value == true),
                      title: const Text('先强制拉取未同步数据再擦除'),
                      subtitle: const Text('默认不勾选；设备丢失场景请直接擦除'),
                    ),
                  if (record.isBlacklisted) ...<Widget>[
                    const SizedBox(height: 8),
                    const Text(
                      '该设备已被拉黑：擦除指令会先排队；解除拉黑并重新配对后才会执行。',
                      style: TextStyle(color: Colors.red),
                    ),
                  ],
                  TextField(
                    controller: controller,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: '输入手机别名以确认',
                      hintText: record.displayAlias,
                      errorText: error,
                    ),
                    onChanged: (_) {
                      if (error != null) {
                        setDialogState(() => error = null);
                      }
                    },
                  ),
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Colors.red),
                onPressed: () {
                  if (controller.text.trim() != record.displayAlias) {
                    setDialogState(() => error = '请输入完整手机别名');
                    return;
                  }
                  Navigator.of(ctx).pop(true);
                },
                child: const Text('确认擦除'),
              ),
            ],
          );
        },
      ),
    );
    controller.dispose();
    if (confirmed != true || !mounted) return;
    final PcRemoteWipeDispatchResult result = await _server.requestRemoteWipe(
      record.deviceId,
      pullFirst: online && pullFirst,
    );
    if (!mounted) return;
    final String message;
    if (!result.found) {
      message = '设备记录不存在';
    } else if (result.sent) {
      message = '已向「${record.displayAlias}」下发远程擦除指令';
    } else {
      message = record.isBlacklisted
          ? '设备已拉黑，擦除指令已排队；解除拉黑并重新配对后优先执行'
          : '设备当前离线，已排队，下次上线将优先擦除';
    }
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    setState(() {});
  }

  static String _wipeStatusLabel(PcDeviceRecord record) {
    if (record.wipeStatus == PcDeviceWipeStatus.completed &&
        record.lastWipedAt != null) {
      return '已于 ${_formatTime(record.lastWipedAt!.toLocal())} 远程擦除';
    }
    switch (record.wipeStatus) {
      case PcDeviceWipeStatus.pending:
        return '远程擦除待执行';
      case PcDeviceWipeStatus.dispatched:
        return '远程擦除已下发，等待回执（旧版客户端可能不支持）';
      case PcDeviceWipeStatus.failed:
        return '远程擦除失败${(record.wipeError ?? '').isEmpty ? '' : '：${record.wipeError}'}';
      case PcDeviceWipeStatus.completed:
      case PcDeviceWipeStatus.none:
        return '';
    }
  }

  Future<void> _showBlacklist() async {
    final List<PcDeviceRecord> blocked = _records
        .where((PcDeviceRecord item) => item.isBlacklisted)
        .toList();
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('黑名单管理'),
        content: SizedBox(
          width: 520,
          height: 320,
          child: blocked.isEmpty
              ? const Center(child: Text('暂无黑名单设备'))
              : ListView.separated(
                  itemCount: blocked.length,
                  separatorBuilder: (BuildContext _, int _) =>
                      const Divider(height: 1),
                  itemBuilder: (BuildContext context, int index) {
                    final PcDeviceRecord item = blocked[index];
                    return ListTile(
                      title: Text(item.displayAlias),
                      subtitle: Text(item.lastIp ?? item.deviceId),
                      trailing: TextButton(
                        onPressed: () async {
                          await _server.unblockDevice(item.deviceId);
                          if (context.mounted) Navigator.of(ctx).pop();
                        },
                        child: const Text('解除拉黑'),
                      ),
                    );
                  },
                ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<PcDeviceSession> online = _server.devices.toList(
      growable: false,
    );
    return DefaultTabController(
      length: 2,
      child: AlertDialog(
        title: Row(
          children: <Widget>[
            const Icon(Icons.devices_other, size: 22),
            const SizedBox(width: 8),
            const Text('设备管理'),
            const Spacer(),
            TextButton(
              onPressed: () => unawaited(_showBlacklist()),
              child: const Text('黑名单管理'),
            ),
          ],
        ),
        content: SizedBox(
          width: 680,
          height: MediaQuery.of(context).size.height * 0.6,
          child: Column(
            children: <Widget>[
              TabBar(
                tabs: <Widget>[
                  Tab(text: '当前在线（${online.length}）'),
                  Tab(text: '历史设备（${_records.length}）'),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: TabBarView(
                  children: <Widget>[_onlineTab(online), _historyTab()],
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
      ),
    );
  }

  Widget _onlineTab(List<PcDeviceSession> online) {
    if (online.isEmpty) {
      return const _EmptyState(
        icon: Icons.devices_other,
        title: '暂无在线手机',
        subtitle: '请让手机端在「同步」页连接本机',
      );
    }
    return ListView.separated(
      itemCount: online.length,
      separatorBuilder: (BuildContext _, int _) => const SizedBox(height: 10),
      itemBuilder: (BuildContext context, int index) {
        final PcDeviceSession session = online[index];
        final PcDeviceRecord? record = _server.deviceRegistry.byDeviceId(
          session.deviceId,
        );
        final String alias = record?.displayAlias ?? session.deviceName;
        final String system = session.systemVersion.trim().isEmpty
            ? '—'
            : session.systemVersion.trim();
        final String battery = session.batteryLevel == null
            ? '—'
            : '${session.batteryLevel}%';
        final String latency = session.latencyMs == null
            ? '—'
            : '${session.latencyMs}ms';
        final bool syncing = _server.isSyncRequestPending(session.deviceId);
        final List<String> details = <String>[
          if (session.lastIp.trim().isNotEmpty) 'IP ${session.lastIp.trim()}',
          '系统 $system',
          '电量 $battery',
          '延迟 $latency',
        ];
        return Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            leading: const Icon(Icons.smartphone, color: Colors.green),
            title: Row(
              children: <Widget>[
                Text(
                  alias,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 8),
                const Icon(Icons.circle, size: 10, color: Colors.green),
                const SizedBox(width: 4),
                const Text('在线', style: TextStyle(color: Colors.green)),
              ],
            ),
            subtitle: Text(
              details.isEmpty ? session.lastIp : details.join(' · '),
            ),
            trailing: Wrap(
              spacing: 4,
              children: <Widget>[
                if (record != null) _buildModeMenu(record),
                TextButton.icon(
                  onPressed: syncing
                      ? null
                      : () => unawaited(_forceSync(session)),
                  icon: syncing
                      ? const SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync, size: 16),
                  label: Text(syncing ? '同步中' : '强制同步'),
                ),
                TextButton(
                  onPressed: record == null
                      ? null
                      : () => unawaited(_rename(record)),
                  child: const Text('重命名'),
                ),
                if (record != null)
                  TextButton(
                    onPressed: () =>
                        unawaited(_confirmRemoteWipe(record, online: true)),
                    child: const Text(
                      '远程擦除',
                      style: TextStyle(color: Colors.red),
                    ),
                  ),
                TextButton(
                  onPressed: () =>
                      unawaited(_server.disconnectDevice(session.deviceId)),
                  child: const Text(
                    '断开连接',
                    style: TextStyle(color: Colors.red),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _historyTab() {
    if (_records.isEmpty) {
      return const _EmptyState(
        icon: Icons.history,
        title: '暂无历史设备',
        subtitle: '手机完成首次配对后会出现在这里',
      );
    }
    return ListView.separated(
      itemCount: _records.length,
      separatorBuilder: (BuildContext _, int _) => const SizedBox(height: 10),
      itemBuilder: (BuildContext context, int index) {
        final PcDeviceRecord record = _records[index];
        final bool online = _server.isDeviceOnline(record.deviceId);
        final DateTime? last = record.lastConnectedAt?.toLocal();
        final String wipeLabel = _wipeStatusLabel(record);
        final String subtitle = <String>[
          if (last != null) _formatTime(last),
          record.lastIp ?? record.deviceId,
          if (wipeLabel.isNotEmpty) wipeLabel,
        ].join(' · ');
        final List<Widget> actions = <Widget>[];
        if (record.isBlacklisted) {
          actions.add(
            TextButton(
              onPressed: () =>
                  unawaited(_server.unblockDevice(record.deviceId)),
              child: const Text('解除拉黑'),
            ),
          );
          actions.add(
            TextButton(
              onPressed: () =>
                  unawaited(_confirmRemoteWipe(record, online: online)),
              child: const Text('远程擦除', style: TextStyle(color: Colors.red)),
            ),
          );
        } else {
          actions.add(
            TextButton(
              onPressed: () => unawaited(_reconnect(record)),
              child: Text(online ? '刷新会话' : '重连'),
            ),
          );
          actions.add(_buildModeMenu(record));
          actions.add(
            TextButton(
              onPressed: online ? null : () => unawaited(_delete(record)),
              child: const Text('删除记录'),
            ),
          );
          actions.add(
            TextButton(
              onPressed: () =>
                  unawaited(_confirmRemoteWipe(record, online: online)),
              child: const Text('远程擦除', style: TextStyle(color: Colors.red)),
            ),
          );
          actions.add(
            TextButton(
              onPressed: () => unawaited(_confirmBlacklist(record)),
              child: const Text('加入黑名单', style: TextStyle(color: Colors.red)),
            ),
          );
        }
        return Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            leading: Icon(
              record.isBlacklisted ? Icons.block : Icons.history,
              color: record.isBlacklisted ? Colors.red : null,
            ),
            title: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    record.displayAlias,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                if (record.isTrusted && !record.isBlacklisted)
                  const Chip(
                    label: Text('已信任'),
                    visualDensity: VisualDensity.compact,
                  ),
                if (record.isBlacklisted)
                  const Chip(
                    label: Text('黑名单'),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
            subtitle: Text(subtitle),
            trailing: Wrap(spacing: 2, children: actions),
          ),
        );
      },
    );
  }

  static String _formatTime(DateTime at) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${at.year}-${two(at.month)}-${two(at.day)} '
        '${two(at.hour)}:${two(at.minute)}';
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 40, color: const Color(0xFF98A2B3)),
          const SizedBox(height: 8),
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: const TextStyle(color: Color(0xFF667085)),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
