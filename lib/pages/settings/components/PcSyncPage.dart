import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../components/CommonToast.dart';
import '../../../components/CustomAppBar.dart';
import '../../../constants/AppConstants.dart';
import '../../../services/PcHubClient.dart';
import '../../../services/PcHubSettingsStore.dart';
import '../../../services/PcHubSyncService.dart';
import '../../../viewmodels/CustomerProvider.dart';

/// 手机端与 PC Hub 的配对与同步页面。
class PcSyncPage extends ConsumerStatefulWidget {
  const PcSyncPage({super.key});

  @override
  ConsumerState<PcSyncPage> createState() => _PcSyncPageState();
}

class _PcSyncPageState extends ConsumerState<PcSyncPage> {
  static const Duration _pairTimeout = Duration(seconds: 30);
  static const Duration _syncTimeout = Duration(seconds: 90);

  final PcHubSettingsStore _store = PcHubSettingsStore();
  final TextEditingController _addressController = TextEditingController();
  final TextEditingController _codeController = TextEditingController();

  PcHubSettings? _settings;
  bool _busy = false;
  String? _error;
  String? _info;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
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
      final Uri? baseUri = settings.baseUri;
      final String? token = settings.token;
      if (!settings.paired || baseUri == null || token == null) {
        throw const PcHubException('尚未配对，请先填写配对码并配对');
      }
      final PcHubClient client = PcHubClient(baseUri: baseUri, token: token);
      final storage = ref.read(storageServiceProvider);
      final PcHubSyncService service = PcHubSyncService(
        gateway: client,
        loadAll: storage.getAllCustomers,
        saveAll: storage.saveCustomers,
      );
      final PcHubSyncOutcome outcome =
          await service.sync(since: settings.lastSyncAt).timeout(_syncTimeout);
      await _store.saveLastSyncAt(DateTime.now());
      await ref.read(customerListProvider.notifier).loadCustomers();
      await _reload();
      if (mounted) {
        final String summary = outcome.unchanged
            ? '已是最新，无需同步'
            : '同步完成：拉取 ${outcome.pulled} 条，推送 ${outcome.pushed} 条';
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
                  onPressed: _busy ? null : _pair,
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

  static const String _helpText = '说明：手机与电脑需在可互相访问的网络上。推荐在 NAS 上配置反向代理，'
      '把 https 域名转发到电脑的 PC Hub 端口，这样不需要给电脑单独装证书。'
      '配对码在电脑端界面显示，配对成功后通行证会加密保存在本机。';
}
