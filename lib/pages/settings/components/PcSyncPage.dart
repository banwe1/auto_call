import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../components/CommonToast.dart';
import '../../../components/CustomAppBar.dart';
import '../../../constants/AppConstants.dart';
import '../../../services/PcHubAutoSync.dart';
import '../../../services/PcHubAutoSyncProvider.dart';
import '../../../services/PcHubClient.dart';
import '../../../services/PcHubDiscovery.dart';
import '../../../services/PcHubLiveSync.dart';
import '../../../services/PcHubSettingsStore.dart';

/// 手机端与 PC Hub 的配对与同步页面。
class PcSyncPage extends ConsumerStatefulWidget {
  const PcSyncPage({super.key});

  @override
  ConsumerState<PcSyncPage> createState() => _PcSyncPageState();
}

class _PcSyncPageState extends ConsumerState<PcSyncPage> {
  static const Duration _pairTimeout = Duration(seconds: 30);

  final PcHubDiscovery _discovery = PcHubDiscovery();
  late final PcHubSettingsStore _store;
  late final PcHubAutoSync _autoSync;
  final TextEditingController _addressController = TextEditingController();
  final TextEditingController _codeController = TextEditingController();

  PcHubSettings? _settings;
  bool _busy = false;
  bool _searching = false;
  bool _searched = false;
  String? _discoveryError;
  String? _error;
  String? _info;

  @override
  void initState() {
    super.initState();
    _store = ref.read(pcHubSettingsStoreProvider);
    _autoSync = ref.read(pcHubAutoSyncProvider);
    _reload();
  }

  @override
  void dispose() {
    unawaited(_discovery.dispose());
    _addressController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    try {
      final PcHubSettings settings = await _store.load();
      if (!mounted) return;
      setState(() {
        _settings = settings;
        if (_addressController.text.trim().isEmpty &&
            settings.baseUrl != null) {
          _addressController.text = settings.baseUrl!;
        }
      });
    } catch (error) {
      _fail('读取本地配置失败：$error');
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _error = message;
      _info = null;
    });
    CommonToast.error(message, context: context);
  }

  /// 扫描局域网内的电脑；扫描时长由 [PcHubDiscovery.scanDuration] 决定。
  Future<void> _startDiscovery() async {
    if (_searching) return;
    setState(() {
      _searching = true;
      _searched = true;
      _discoveryError = null;
    });
    await _discovery.start();
    await Future<void>.delayed(_discovery.scanDuration);
    if (!mounted) return;
    final int count = _discovery.servers.value.length;
    setState(() {
      _searching = false;
      _discoveryError = _discovery.error;
    });
    if (count == 0) {
      CommonToast.show('未发现电脑，请确认手机与电脑在同一局域网', context: context);
    }
  }

  /// 点击发现结果：把地址填进输入框，配对码仍需手填。
  void _applyServer(PcHubDiscoveredServer server) {
    _addressController.text = server.uri.toString();
    setState(() {
      _error = null;
      _info = '已填入 ${server.label}，请输入电脑上显示的配对码';
    });
  }

  Future<void> _pair() async {
    final String code = _codeController.text.trim();
    if (code.isEmpty) {
      _fail('请填写电脑上显示的配对码');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      final Uri uri = PcHubEndpoint.parse(_addressController.text);
      final PcHubClient client = PcHubClient(baseUri: uri);
      await client.health().timeout(_pairTimeout);
      final String token = await client.pair(code).timeout(_pairTimeout);
      await _store.saveEndpoint(uri);
      await _store.saveToken(token);
      await _store.saveLastSyncAt(null);
      await _autoSync.reconfigure();
      _codeController.clear();
      await _reload();
      if (mounted) {
        setState(() => _info = '配对成功，可以开始同步了');
        CommonToast.success('配对成功', context: context);
      }
    } on PcHubEndpointException catch (error) {
      _fail(error.message);
    } on PcHubException catch (error) {
      _fail(error.message);
    } catch (error) {
      _fail('配对失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sync() async {
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      final PcHubSettings settings = await _store.load();
      if (!settings.paired) {
        throw const PcHubException('尚未配对，请先填写配对码并配对');
      }
      await _autoSync.syncNow();
      final String? failure = _autoSync.lastError.value;
      if (failure != null) {
        _fail(failure);
        return;
      }
      await _reload();
      if (mounted) {
        final int pending = _autoSync.pendingCount.value;
        final String summary = pending > 0 ? '同步完成，仍有 $pending 条待推送' : '同步完成';
        setState(() => _info = summary);
        CommonToast.success(summary, context: context);
      }
    } on PcHubException catch (error) {
      _fail(error.message);
    } catch (error) {
      _fail('同步失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unpair() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('解除配对'),
        content: const Text('解除后将删除本机保存的通行证，需要重新配对才能同步。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(AppConstants.BTN_CANCEL),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(AppConstants.BTN_CONFIRM),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      await _store.clear();
      await _autoSync.reconfigure();
      _addressController.clear();
      await _reload();
      if (mounted) setState(() => _info = '已解除配对');
    } catch (error) {
      _fail('解除配对失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final PcHubSettings? settings = _settings;
    final bool paired = settings?.paired ?? false;

    return Scaffold(
      appBar: const CustomAppBar(
        title: AppConstants.LABEL_PC_SYNC,
        showDefaultActions: false,
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppConstants.PADDING),
        children: <Widget>[
          Card(
            child: ListTile(
              leading: Icon(
                paired ? Icons.cloud_done : Icons.cloud_off,
                color: paired
                    ? theme.colorScheme.primary
                    : theme.colorScheme.error,
              ),
              title: Text(paired ? '已配对' : '未配对'),
              subtitle: Text(_statusSubtitle(settings)),
              isThreeLine: paired,
            ),
          ),
          AnimatedBuilder(
            animation: Listenable.merge(<Listenable>[
              _autoSync.phase,
              _autoSync.liveStatus,
              _autoSync.pendingCount,
            ]),
            builder: (BuildContext context, Widget? child) => Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _autoSyncLine(),
                style: TextStyle(
                  fontSize: AppConstants.FONT_SIZE_SMALL,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _addressController,
            enabled: !_busy,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: '服务器地址',
              hintText: '例如 pchub.example.com',
              helperText: '填写域名或 https 地址，端口默认 443',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              OutlinedButton.icon(
                onPressed: (_busy || _searching) ? null : _startDiscovery,
                icon: _searching
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.wifi_find),
                label: Text(_searching ? '正在搜索…' : '搜索电脑'),
              ),
              if (_searched && !_searching)
                Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Text(
                    '发现 ${_discovery.servers.value.length} 台',
                    style: TextStyle(
                      fontSize: AppConstants.FONT_SIZE_SMALL,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                    ),
                  ),
                ),
            ],
          ),
          if (_discoveryError != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '自动搜索不可用，可继续手动输入地址',
                style: TextStyle(
                  fontSize: AppConstants.FONT_SIZE_SMALL,
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          ValueListenableBuilder<List<PcHubDiscoveredServer>>(
            valueListenable: _discovery.servers,
            builder: (
              BuildContext context,
              List<PcHubDiscoveredServer> servers,
              Widget? child,
            ) {
              if (servers.isEmpty) return const SizedBox.shrink();
              return Card(
                margin: const EdgeInsets.only(top: 8),
                child: Column(
                  children: <Widget>[
                    for (final PcHubDiscoveredServer server in servers)
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.computer),
                        title: Text(server.name),
                        subtitle: Text('${server.host}:${server.port}'),
                        trailing: const Icon(Icons.chevron_right, size: 18),
                        onTap: _busy ? null : () => _applyServer(server),
                      ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _codeController,
            enabled: !_busy,
            keyboardType: TextInputType.visiblePassword,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(
              labelText: '配对码',
              hintText: '电脑端界面显示的配对码',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              Expanded(
                child: FilledButton.icon(
                  onPressed: (_busy || _searching) ? null : _pair,
                  icon: const Icon(Icons.link),
                  label: Text(paired ? '重新配对' : '配对'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: (_busy || !paired) ? null : _sync,
                  icon: const Icon(Icons.sync),
                  label: const Text('立即同步'),
                ),
              ),
            ],
          ),
          if (paired)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _busy ? null : _unpair,
                child: const Text('解除配对'),
              ),
            ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: LinearProgressIndicator(),
            ),
          if (_error != null)
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          if (_info != null)
            Text(_info!, style: TextStyle(color: theme.colorScheme.primary)),
          const SizedBox(height: 24),
          Text(
            _helpText,
            style: TextStyle(
              fontSize: AppConstants.FONT_SIZE_SMALL,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  /// 自动同步状态一句话，显示在配对状态卡下方。
  String _autoSyncLine() {
    final PcHubAutoSyncPhase phase = _autoSync.phase.value;
    final PcHubLiveStatus live = _autoSync.liveStatus.value;
    final int pending = _autoSync.pendingCount.value;
    final String phaseText = switch (phase) {
      PcHubAutoSyncPhase.idle => '自动同步未启动',
      PcHubAutoSyncPhase.unpaired => '未配对',
      PcHubAutoSyncPhase.ready => '自动同步已开启',
      PcHubAutoSyncPhase.syncing => '正在同步',
      PcHubAutoSyncPhase.retrying => '同步失败，将自动重试',
    };
    final String liveText = switch (live) {
      PcHubLiveStatus.stopped => '实时连接未启动',
      PcHubLiveStatus.offline => '实时连接断开，重连中',
      PcHubLiveStatus.online => '实时连接已建立',
    };
    final String pendingText = pending > 0 ? '，待同步 $pending 条' : '';
    return '$phaseText · $liveText$pendingText';
  }

  String _statusSubtitle(PcHubSettings? settings) {
    if (settings == null) return '读取中…';
    if (!settings.paired) return '填写服务器地址与配对码后点击「配对」';
    return <String>[
      if (settings.baseUrl != null) settings.baseUrl!,
      settings.lastSyncAt == null
          ? '尚未同步过'
          : '上次同步：${_formatTime(settings.lastSyncAt!)}',
    ].join('\n');
  }

  static String _formatTime(DateTime time) =>
      '${time.year}/${_two(time.month)}/${_two(time.day)} '
      '${_two(time.hour)}:${_two(time.minute)}';

  static String _two(int value) => value.toString().padLeft(2, '0');

  static const String _helpText = '说明：配对成功后，电脑端可勾选客户并「发送拨号任务」，手机会自动建立拨打批次并开始拨号；'
      '电脑端还能远程暂停 / 继续 / 停止，并查看手机上的批次。'
      '手机与电脑需在可互相访问的网络上。同一局域网可直接点「搜索电脑」自动发现，'
      '发现结果只包含地址，配对码仍需从电脑端界面读取后填写。'
      '跨网络访问推荐在 NAS 上配置反向代理，把 https 域名转发到电脑的 PC Hub 端口，这样不需要给电脑单独装证书。'
      '配对成功后通行证会加密保存在本机。';
}
