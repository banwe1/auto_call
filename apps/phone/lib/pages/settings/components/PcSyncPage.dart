import 'dart:async';
import 'dart:io';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../components/CommonToast.dart';
import '../../../components/CustomAppBar.dart';
import '../../../constants/AppConstants.dart';
import '../../../services/DeviceTelemetry.dart';
import '../../../services/PcHubAutoSync.dart';
import '../../../services/PcHubAutoSyncProvider.dart';
import '../../../services/PcHubClient.dart';
import '../../../services/PcHubDiscovery.dart';
import '../../../services/PcHubLiveSync.dart';
import '../../../services/PcHubManualSync.dart';
import '../../../services/PcHubSettingsStore.dart';
import 'PairingScannerPage.dart';
import 'PcPairingCodeField.dart';

/// 手机端与 PC Hub 的配对与同步页面。
class PcSyncPage extends ConsumerStatefulWidget {
  const PcSyncPage({super.key});

  @override
  ConsumerState<PcSyncPage> createState() => _PcSyncPageState();
}

class _PcSyncPageState extends ConsumerState<PcSyncPage> {
  static const Duration _pairTimeout = Duration(seconds: 45);

  final PcHubDiscovery _discovery = PcHubDiscovery();
  late final PcHubSettingsStore _store;
  late final PcHubAutoSync _autoSync;
  late final PcHubManualSync _manualSync;
  final TextEditingController _addressController = TextEditingController();
  final TextEditingController _codeController = TextEditingController();
  final FocusNode _addressFocus = FocusNode();
  final FocusNode _codeFocus = FocusNode();

  PcHubSettings? _settings;
  PcHubDeviceIdentity? _identity;
  List<PcHubRecentServer> _recent = <PcHubRecentServer>[];
  List<PcHubBlacklistedServer> _blacklist = <PcHubBlacklistedServer>[];
  bool _busy = false;
  bool _uploading = false;
  bool _pulling = false;
  bool _instantSyncing = false;
  int _pendingUpload = 0;
  bool _searching = false;
  bool _searched = false;
  bool _showRecent = false;
  bool _clipboardChecked = false;
  bool _codeClipboardChecked = false;
  String? _lastPromptedClipboardText;
  String? _discoveryError;
  String? _error;
  String? _info;

  @override
  void initState() {
    super.initState();
    _store = ref.read(pcHubSettingsStoreProvider);
    _autoSync = ref.read(pcHubAutoSyncProvider);
    _manualSync = ref.read(pcHubManualSyncProvider);
    _addressFocus.addListener(_onAddressFocusChanged);
    _codeFocus.addListener(_onCodeFocusChanged);
    _reload();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_checkClipboardOnOpen());
    });
  }

  void _onAddressFocusChanged() {
    if (!mounted) return;
    if (_addressFocus.hasFocus && !_showRecent) {
      setState(() => _showRecent = true);
    }
  }

  void _onCodeFocusChanged() {
    if (!_codeFocus.hasFocus || _codeClipboardChecked) return;
    _codeClipboardChecked = true;
    unawaited(_checkClipboardOnCodeFocus());
  }

  @override
  void dispose() {
    unawaited(_discovery.dispose());
    _addressFocus.removeListener(_onAddressFocusChanged);
    _codeFocus.removeListener(_onCodeFocusChanged);
    _addressFocus.dispose();
    _codeFocus.dispose();
    _addressController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    try {
      final PcHubSettings settings = await _store.load();
      final PcHubDeviceIdentity identity = await _store.loadIdentity();
      final List<PcHubRecentServer> recent = await _store.loadRecentServers();
      final List<PcHubBlacklistedServer> blacklist =
          await _store.loadBlacklistedServers();
      if (!mounted) return;
      setState(() {
        _settings = settings;
        _identity = identity;
        _recent = recent;
        _blacklist = blacklist;
        if (_addressController.text.trim().isEmpty &&
            settings.baseUrl != null) {
          _addressController.text = settings.baseUrl!;
        }
      });
      await _refreshPending();
    } catch (error) {
      _fail('读取本地配置失败：$error');
    }
  }

  /// 刷新「待上传」角标数量。
  Future<void> _refreshPending() async {
    try {
      final int count = await _manualSync.pendingUploadCount();
      if (!mounted) return;
      setState(() => _pendingUpload = count);
    } catch (_) {
      // 统计失败不阻塞页面，角标保持上次值。
    }
  }

  /// 上传数据：把本地通话记录与批次增量推给电脑（联系人不再上传）。
  Future<void> _upload() async {
    if (_uploading || _busy) return;
    setState(() {
      _uploading = true;
      _error = null;
      _info = null;
    });
    try {
      final PcHubManualSyncResult result = await _manualSync.upload();
      await _refreshPending();
      await _reload();
      if (!mounted) return;
      final List<String> parts = <String>[
        if (result.pushed > 0) '${result.pushed} 条联系人',
        if (result.batchesPushed > 0) '${result.batchesPushed} 个批次',
        if (result.callsPushed > 0) '${result.callsPushed} 条通话记录',
      ];
      final String summary =
          parts.isEmpty ? '已全部同步' : '成功上传 ${parts.join('、')}';
      final String extra =
          result.pulled > 0 ? '，并回填 ${result.pulled} 条电脑较新记录' : '';
      setState(() => _info = '$summary$extra');
      CommonToast.success(summary, context: context);
    } on PcHubException catch (error) {
      _fail(error.message);
    } catch (error) {
      _fail('上传失败：$error');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  /// 获取最新汇总：从电脑拉取增量并写回本地。
  Future<void> _pull() async {
    if (_pulling || _busy) return;
    setState(() {
      _pulling = true;
      _error = null;
      _info = null;
    });
    try {
      final PcHubManualSyncResult result = await _manualSync.pull();
      await _reload();
      if (!mounted) return;
      final String summary =
          result.pulled == 0 ? '已是最新数据' : '发现 ${result.pulled} 条新数据，已更新本地';
      final String batchPart =
          result.batchesPulled > 0 ? '，另更新 ${result.batchesPulled} 个批次' : '';
      final String callPart =
          result.callsPulled > 0 ? '，另更新 ${result.callsPulled} 条通话记录' : '';
      setState(() => _info = '$summary$batchPart$callPart');
      CommonToast.success('$summary$batchPart$callPart', context: context);
    } on PcHubException catch (error) {
      _fail(error.message);
    } catch (error) {
      _fail('获取失败：$error');
    } finally {
      if (mounted) setState(() => _pulling = false);
    }
  }

  /// 立即同步：一键执行一次增量 Push + Pull，完成后保持原模式。
  Future<void> _instantSync() async {
    if (_instantSyncing || _busy) return;
    setState(() {
      _instantSyncing = true;
      _error = null;
      _info = null;
    });
    try {
      await _autoSync.syncNow();
      await _refreshPending();
      await _reload();
      if (!mounted) return;
      final String? err = _autoSync.lastError.value;
      if (err != null) {
        _fail('立即同步失败：$err');
        return;
      }
      final outcome = _autoSync.lastOutcome;
      final int pushed = (outcome?.pushed ?? 0) +
          (outcome?.batchesPushed ?? 0) +
          (outcome?.callsPushed ?? 0);
      final int pulled = (outcome?.pulled ?? 0) +
          (outcome?.batchesPulled ?? 0) +
          (outcome?.callsPulled ?? 0);
      final String summary = (pushed == 0 && pulled == 0)
          ? '已是最新数据'
          : '同步完成：上传 $pushed 条、更新 $pulled 条';
      setState(() => _info = summary);
      CommonToast.success(summary, context: context);
    } catch (error) {
      _fail('立即同步失败：$error');
    } finally {
      if (mounted) setState(() => _instantSyncing = false);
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
      CommonToast.show('未发现设备，请检查 WiFi、电脑防火墙与同一局域网', context: context);
    }
  }

  /// 点击发现结果：带 pairHint 的直接请求 PC 授权；否则只填地址。
  Future<void> _applyServer(PcHubDiscoveredServer server) async {
    _addressController.text = server.uri.toString();
    setState(() {
      _error = null;
      _info = server.pairHint == null || server.pairHint!.isEmpty
          ? '已填入 ${server.label}，请输入电脑上显示的 6 位配对码'
          : '正在请求电脑授权…请在电脑端确认';
    });
    if (server.pairHint == null || server.pairHint!.isEmpty) return;
    await _pair(
      discoveryToken: server.pairHint,
      serverId: server.serverId,
      serverName: server.name,
    );
  }

  Future<void> _pair({
    String? discoveryToken,
    String? serverId,
    String? serverName,
  }) async {
    final String code = _codeController.text.trim();
    final String hint = (discoveryToken ?? '').trim();
    if (hint.isEmpty && code.length != 6) {
      _fail('请填写电脑上显示的 6 位配对码');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = hint.isEmpty ? null : '正在请求电脑授权…';
    });
    try {
      final Uri uri = PcHubEndpoint.parse(_addressController.text);
      if (await _store.isServerBlacklisted(
        serverDeviceId: serverId,
        host: uri.host,
        baseUrl: uri.toString(),
      )) {
        throw const PcHubException('该电脑已被你拉黑，请先在「黑名单」中解除');
      }
      final PcHubDeviceIdentity identity =
          _identity ?? await _store.loadIdentity();
      final int? battery = await DeviceTelemetry.batteryLevel();
      final PcHubClient client = PcHubClient(
        baseUri: uri,
        deviceId: identity.deviceId,
        deviceName: identity.name,
        platform: Platform.operatingSystem,
        appVersion: '',
        systemVersion: Platform.operatingSystemVersion,
        batteryLevel: battery,
      );
      final Map<String, dynamic> health =
          await client.health().timeout(_pairTimeout);
      final String actualServerId =
          '${client.serverDeviceId ?? health['serverId'] ?? serverId ?? ''}'
              .trim();
      if (await _store.isServerBlacklisted(
        serverDeviceId: actualServerId,
        host: uri.host,
        baseUrl: uri.toString(),
      )) {
        throw const PcHubException('该电脑已被你拉黑，请先在「黑名单」中解除');
      }
      final String token = await client
          .pair(code, discoveryToken: hint.isEmpty ? null : hint)
          .timeout(_pairTimeout);
      final String actualName =
          '${health['serverName'] ?? serverName ?? ''}'.trim();
      await _store.saveEndpoint(
        uri,
        serverDeviceId: actualServerId.isEmpty ? null : actualServerId,
        serverName: actualName.isEmpty ? serverName : actualName,
      );
      await _store.saveToken(token);
      await _store.saveLastSyncAt(null);
      await _store.rememberServer(
        uri,
        serverDeviceId: actualServerId.isEmpty ? null : actualServerId,
        serverName: actualName.isEmpty ? serverName : actualName,
      );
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

  Future<void> _editIdentityName() async {
    final PcHubDeviceIdentity identity =
        _identity ?? await _store.loadIdentity();
    if (!mounted) return;
    final TextEditingController controller =
        TextEditingController(text: identity.name);
    final String? value = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('修改本机名称'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
          decoration: const InputDecoration(
            labelText: '本机名称',
            hintText: '例如：小明的手机',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text(AppConstants.BTN_CANCEL),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text(AppConstants.BTN_CONFIRM),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null || value.isEmpty) return;
    await _store.saveIdentityName(value);
    await _autoSync.reconfigure();
    await _reload();
    if (mounted) setState(() => _info = '本机名称已保存');
  }

  Future<void> _pasteAddress() async {
    final ClipboardData? data = await Clipboard.getData(Clipboard.kTextPlain);
    final String? text = data?.text;
    if (text == null || text.trim().isEmpty) {
      if (mounted) CommonToast.show('剪贴板没有可用内容', context: context);
      return;
    }
    _applyClipboardText(text);
  }

  Future<void> _pasteCode() async {
    final ClipboardData? data = await Clipboard.getData(Clipboard.kTextPlain);
    final String? text = data?.text;
    final String? code = _sixDigitCode(text);
    if (code == null) {
      if (mounted) CommonToast.show('剪贴板没有 6 位配对码', context: context);
      return;
    }
    _codeController.text = code;
    if (mounted) setState(() => _info = '已粘贴配对码');
  }

  void _applyClipboardText(String raw) {
    final PairingPayload? payload = PairingPayload.tryParse(raw);
    if (payload != null) {
      _addressController.text =
          Uri(scheme: 'http', host: payload.host, port: payload.port)
              .toString();
      _codeController.text = payload.code;
      setState(() {
        _error = null;
        _info = '已识别 ${payload.name} 的配对信息，请点击「配对」';
      });
      return;
    }
    final String text = raw.trim();
    final String? code = _sixDigitCode(text);
    final RegExp addressPattern = RegExp(
      r'(?:(?:https?://)?(?:[a-zA-Z0-9-]+\.)+[a-zA-Z]{2,}|'
      r'(?:\d{1,3}\.){3}\d{1,3})(?::\d{1,5})?(?:/[^\s]*)?',
    );
    final RegExpMatch? match = addressPattern.firstMatch(text);
    if (match == null) {
      if (mounted) CommonToast.show('剪贴板内容不是配对信息', context: context);
      return;
    }
    _addressController.text = match.group(0)!;
    if (code != null) _codeController.text = code;
    setState(() {
      _error = null;
      _info = code == null ? '已填入地址，请补填 6 位配对码' : '已识别地址与配对码';
    });
  }

  Future<void> _checkClipboardOnOpen() async {
    if (_clipboardChecked) return;
    _clipboardChecked = true;
    final ClipboardData? data = await Clipboard.getData(Clipboard.kTextPlain);
    final String? text = data?.text;
    if (text == null || text.trim().isEmpty) return;
    final PairingPayload? payload = PairingPayload.tryParse(text);
    final bool looksLikeAddress = RegExp(
      r'(?:(?:https?://)?(?:[a-zA-Z0-9-]+\.)+[a-zA-Z]{2,}|'
      r'(?:\d{1,3}\.){3}\d{1,3})',
    ).hasMatch(text);
    if (payload == null && !looksLikeAddress) return;
    if (!mounted) return;
    _lastPromptedClipboardText = text;
    final bool? fill = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('发现配对信息'),
        content: Text(
          payload == null
              ? '剪贴板里有电脑地址，是否填入表单？'
              : '识别到「${payload.name}」的配对二维码内容，是否填入地址与配对码？',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('忽略'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('填入'),
          ),
        ],
      ),
    );
    if (fill == true && mounted) _applyClipboardText(text);
  }

  /// 配对码输入框首次聚焦时读取一次剪贴板。
  Future<void> _checkClipboardOnCodeFocus() async {
    final ClipboardData? data = await Clipboard.getData(Clipboard.kTextPlain);
    final String? text = data?.text;
    if (text == null || text.trim().isEmpty) return;
    final PairingPayload? payload = PairingPayload.tryParse(text);
    final String? code = _sixDigitCode(text);
    if (payload == null && code == null) return;
    if (_lastPromptedClipboardText == text || !mounted) return;
    _lastPromptedClipboardText = text;
    final bool? fill = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('发现配对码'),
        content: Text(
          payload == null
              ? '剪贴板里有 6 位配对码，是否填入表单？'
              : '识别到「${payload.name}」的配对信息，是否填入地址与配对码？',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('忽略'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('填入'),
          ),
        ],
      ),
    );
    if (fill == true && mounted) _applyClipboardText(text);
  }

  static String? _sixDigitCode(String? raw) {
    if (raw == null) return null;
    final RegExpMatch? match = RegExp(r'(?<!\d)(\d{6})(?!\d)').firstMatch(raw);
    return match?.group(1);
  }

  Future<void> _scanPairingCode() async {
    if (!Platform.isAndroid && !Platform.isIOS) {
      if (mounted) {
        CommonToast.show('当前平台不支持扫码，请手动输入地址与配对码', context: context);
      }
      return;
    }
    final String? raw = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (BuildContext _) => const PairingScannerPage(),
      ),
    );
    if (raw != null && raw.trim().isNotEmpty && mounted) {
      _applyClipboardText(raw);
      CommonToast.show('已识别配对信息，请点击配对', context: context);
    }
  }

  Future<void> _deleteRecent(PcHubRecentServer server) async {
    await _store.removeRecentServer(
      serverDeviceId: server.serverId,
      baseUrl: server.baseUrl,
    );
    await _reload();
    if (mounted) setState(() => _info = '已删除最近使用记录');
  }

  Future<void> _blockServer({
    String? serverId,
    required String name,
    required Uri uri,
  }) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('拉黑这台电脑'),
        content: Text('拉黑「$name」后会移除最近记录；当前已配对时会解除配对并断开连接。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(AppConstants.BTN_CANCEL),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认拉黑'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _store.blockServer(
      uri,
      serverDeviceId: serverId,
      serverName: name,
    );
    final PcHubSettings? settings = _settings;
    final bool isCurrent = settings != null &&
        ((serverId != null &&
                settings.serverDeviceId != null &&
                settings.serverDeviceId == serverId) ||
            (settings.baseUri != null && settings.baseUri!.host == uri.host));
    if (isCurrent) {
      await _store.clear();
      await _autoSync.reconfigure();
      _addressController.clear();
      _codeController.clear();
    }
    await _reload();
    if (mounted) setState(() => _info = '已拉黑「$name」');
  }

  Future<void> _unblock(PcHubBlacklistedServer server) async {
    await _store.unblockServer(
      serverDeviceId: server.serverId,
      host: server.host,
      baseUrl: server.baseUrl,
    );
    await _reload();
    if (mounted) setState(() => _info = '已解除拉黑「${server.name}」');
  }

  Future<void> _showBlacklist() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setSheetState) {
          if (_blacklist.isEmpty) {
            return const Padding(
              padding: EdgeInsets.all(24),
              child: Text('暂无拉黑的电脑'),
            );
          }
          return ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            children: <Widget>[
              const Text(
                '已拉黑的电脑',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              for (final PcHubBlacklistedServer item in _blacklist)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.block, color: Colors.red),
                  title: Text(item.name),
                  subtitle: Text(item.host.isEmpty ? item.baseUrl : item.host),
                  trailing: TextButton(
                    onPressed: () async {
                      await _unblock(item);
                      setSheetState(() {});
                    },
                    child: const Text('解除拉黑'),
                  ),
                ),
            ],
          );
        },
      ),
    );
    await _reload();
  }

  Future<void> _showHelp() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        minChildSize: 0.4,
        maxChildSize: 0.92,
        builder: (BuildContext context, ScrollController controller) =>
            ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
          children: const <Widget>[
            Text(
              '配对说明',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
            SizedBox(height: 16),
            Text('1. 手机与电脑连接同一局域网；电脑端需允许专用网络防火墙（mDNS 5353、UDP 47833）。'),
            SizedBox(height: 8),
            Text('2. 打开手机「同步」页，点「搜索电脑」自动发现，或直接扫描电脑设置页二维码。'),
            SizedBox(height: 8),
            Text('3. 也可手动填写电脑 IP 与 6 位配对码；局域网 IP 会自动补 :47832，公网域名走 HTTPS 443。'),
            SizedBox(height: 8),
            Text('4. 首次连接电脑会弹出授权窗口，点击「同意并信任」后才会下发通行证。'),
            SizedBox(height: 8),
            Text('5. 配对成功后自动同步；断网恢复会自动重连，无需重复操作。'),
            SizedBox(height: 8),
            Text('6. 跨网络访问推荐在 NAS 配置反向代理，将 HTTPS 域名转发到电脑的 PC Hub 端口。'),
            SizedBox(height: 8),
            Text('7. 最近使用可删除或拉黑电脑；被拉黑的电脑在连接前会被直接拦截。'),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final PcHubSettings? settings = _settings;
    final bool paired = settings?.paired ?? false;
    final PcHubDeviceIdentity? identity = _identity;

    return Scaffold(
      appBar: const CustomAppBar(
        title: AppConstants.LABEL_PC_SYNC,
        showDefaultActions: false,
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppConstants.PADDING),
        children: <Widget>[
          ListenableBuilder(
            listenable: Listenable.merge(<Listenable>[
              _autoSync.phase,
              _autoSync.liveStatus,
              _autoSync.lastSyncedAt,
              _autoSync.syncMode,
            ]),
            builder: (BuildContext _, Widget? __) =>
                _buildStatusCard(theme, settings, paired),
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              const Icon(Icons.phone_android, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '本机名称：${identity?.name ?? '我的手机'}',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              TextButton(
                onPressed: _busy ? null : _editIdentityName,
                child: const Text('编辑'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _addressController,
            focusNode: _addressFocus,
            enabled: !_busy,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: '电脑地址',
              hintText: '输入电脑 IP 或域名',
              helperText: '局域网自动补 :47832；公网域名走 HTTPS 443',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: '粘贴',
                onPressed: _busy ? null : _pasteAddress,
                icon: const Icon(Icons.content_paste),
              ),
            ),
            onChanged: (_) {
              if (!_showRecent) setState(() => _showRecent = true);
            },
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
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '自动搜索不可用，可继续手动输入地址',
                      style: TextStyle(
                        fontSize: AppConstants.FONT_SIZE_SMALL,
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: (_busy || _searching) ? null : _startDiscovery,
                    child: const Text('重试'),
                  ),
                ],
              ),
            ),
          if (_showRecent && (_recent.isNotEmpty || _blacklist.isNotEmpty))
            _buildRecentCard(theme),
          ValueListenableBuilder<List<PcHubDiscoveredServer>>(
            valueListenable: _discovery.servers,
            builder: (
              BuildContext context,
              List<PcHubDiscoveredServer> servers,
              Widget? child,
            ) {
              if (servers.isEmpty) {
                if (!_searched || _searching) return const SizedBox.shrink();
                return Card(
                  margin: const EdgeInsets.only(top: 8),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.wifi_off, color: theme.colorScheme.error),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Text('未发现设备，请检查 WiFi 和防火墙'),
                        ),
                      ],
                    ),
                  ),
                );
              }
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
                        trailing: server.pairHint != null &&
                                server.pairHint!.isNotEmpty
                            ? const Chip(
                                label: Text('可直接授权'),
                                visualDensity: VisualDensity.compact,
                              )
                            : const Icon(Icons.chevron_right, size: 18),
                        onTap: _busy ? null : () => _applyServer(server),
                      ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 18),
          Row(
            children: <Widget>[
              const Text('配对码'),
              const Spacer(),
              TextButton.icon(
                onPressed: _busy ? null : _pasteCode,
                icon: const Icon(Icons.content_paste, size: 16),
                label: const Text('粘贴'),
              ),
              TextButton.icon(
                onPressed: _busy ? null : _scanPairingCode,
                icon: const Icon(Icons.qr_code_scanner, size: 18),
                label: const Text('扫一扫'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          PcPairingCodeField(
            controller: _codeController,
            focusNode: _codeFocus,
            enabled: !_busy,
            onSubmitted: (_) {
              if (!_busy) unawaited(_pair());
            },
          ),
          const SizedBox(height: 16),
          if (paired)
            Row(
              children: <Widget>[
                Expanded(
                  child: FilledButton.icon(
                    onPressed: (_busy || _uploading || _pendingUpload == 0)
                        ? null
                        : _upload,
                    icon: _uploading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.cloud_upload_outlined),
                    label: Text(
                      _pendingUpload > 0 ? '上传数据 ($_pendingUpload)' : '已全部同步',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: (_busy || _pulling) ? null : _pull,
                    icon: _pulling
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.cloud_download_outlined),
                    label: const Text('获取最新汇总'),
                  ),
                ),
              ],
            )
          else
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _busy ? null : () => _pair(),
                icon: const Icon(Icons.link),
                label: const Text('配对'),
              ),
            ),
          if (paired) _buildModeCard(theme),
          if (paired)
            Align(
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  TextButton(
                    onPressed: _busy ? null : () => _pair(),
                    child: const Text('重新配对'),
                  ),
                  TextButton(
                    onPressed: _busy ? null : _unpair,
                    child: const Text('解除配对'),
                  ),
                ],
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
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.center,
            child: TextButton.icon(
              onPressed: _showHelp,
              icon: const Icon(Icons.help_outline, size: 18),
              label: const Text('查看配对说明'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusCard(
    ThemeData theme,
    PcHubSettings? settings,
    bool paired,
  ) {
    final (String text, Color color) = _autoSyncBadge(paired);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Container(
              width: 12,
              height: 12,
              margin: const EdgeInsets.only(top: 5),
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          paired ? (settings?.serverName ?? '已连接的电脑') : '未配对',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          text,
                          style: TextStyle(fontSize: 12, color: color),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    paired
                        ? _statusSubtitle(settings)
                        : '填写电脑地址与 6 位配对码，或搜索/扫码自动填入',
                    style: TextStyle(
                      fontSize: AppConstants.FONT_SIZE_SMALL,
                      color:
                          theme.colorScheme.onSurface.withValues(alpha: 0.65),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecentCard(ThemeData theme) {
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              const Padding(
                padding: EdgeInsets.only(left: 16),
                child: Text(
                  '最近使用',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              const Spacer(),
              if (_blacklist.isNotEmpty)
                TextButton(
                  onPressed: _showBlacklist,
                  child: Text('黑名单（${_blacklist.length}）'),
                ),
            ],
          ),
          for (final PcHubRecentServer server in _recent)
            ListTile(
              dense: true,
              leading: const Icon(Icons.computer),
              title: Text(server.name),
              subtitle: Text(
                '${server.uri?.host ?? server.baseUrl} · '
                '${_formatRecentTime(server.lastUsedAt)}',
              ),
              trailing: PopupMenuButton<String>(
                onSelected: (String value) {
                  if (value == 'delete') {
                    unawaited(_deleteRecent(server));
                  } else if (value == 'block') {
                    final Uri? uri = server.uri;
                    if (uri != null) {
                      unawaited(_blockServer(
                        serverId: server.serverId,
                        name: server.name,
                        uri: uri,
                      ));
                    }
                  }
                },
                itemBuilder: (BuildContext _) => const <PopupMenuEntry<String>>[
                  PopupMenuItem<String>(value: 'delete', child: Text('删除记录')),
                  PopupMenuItem<String>(
                    value: 'block',
                    child: Text('拉黑电脑'),
                  ),
                ],
              ),
              onTap: _busy
                  ? null
                  : () {
                      _addressController.text = server.baseUrl;
                      setState(() => _info = '已填入 ${server.name}');
                    },
            ),
          if (_blacklist.isNotEmpty) ...<Widget>[
            const Divider(height: 1),
            for (final PcHubBlacklistedServer item in _blacklist)
              ListTile(
                dense: true,
                leading: const Icon(Icons.block, color: Colors.red),
                title: Text(item.name),
                subtitle: Text(item.host.isEmpty ? item.baseUrl : item.host),
                trailing: TextButton(
                  onPressed: () => unawaited(_unblock(item)),
                  child: const Text('解除拉黑'),
                ),
              ),
          ],
          const SizedBox(height: 4),
        ],
      ),
    );
  }

  Widget _buildModeCard(ThemeData theme) {
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: <Widget>[
            ValueListenableBuilder<PcHubSyncMode>(
              valueListenable: _autoSync.syncMode,
              builder: (BuildContext _, PcHubSyncMode mode, Widget? __) {
                final bool auto = mode == PcHubSyncMode.auto;
                return SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('自动同步'),
                  subtitle: Text(
                    auto ? '自动接收电脑变更并定时同步' : '手动模式：点「立即同步」才上传/拉取',
                  ),
                  value: auto,
                  onChanged: _busy
                      ? null
                      : (bool value) {
                          unawaited(
                            _autoSync.setLocalMode(
                              value ? PcHubSyncMode.auto : PcHubSyncMode.manual,
                            ),
                          );
                        },
                );
              },
            ),
            const SizedBox(height: 4),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: (_busy || _instantSyncing) ? null : _instantSync,
                icon: _instantSyncing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.sync),
                label: Text(
                  _pendingUpload > 0 ? '立即同步（待上传 $_pendingUpload）' : '立即同步',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  (String, Color) _autoSyncBadge(bool paired) {
    if (!paired) return ('未配对', Colors.orange);
    final PcHubAutoSyncPhase phase = _autoSync.phase.value;
    final PcHubLiveStatus live = _autoSync.liveStatus.value;
    final bool auto = _autoSync.syncMode.value == PcHubSyncMode.auto;
    if (phase == PcHubAutoSyncPhase.syncing) return ('同步中', Colors.blue);
    if (phase == PcHubAutoSyncPhase.retrying) return ('同步失败', Colors.red);
    if (live == PcHubLiveStatus.offline) return ('重连中', Colors.orange);
    return auto ? ('自动同步已开启', Colors.green) : ('手动同步模式', Colors.blueGrey);
  }

  String _statusSubtitle(PcHubSettings? settings) {
    if (settings == null) return '读取中…';
    final Uri? uri = settings.baseUri;
    final DateTime? lastSync =
        _autoSync.lastSyncedAt.value ?? settings.lastSyncAt;
    return <String>[
      if (uri != null) PcHubEndpoint.displayAddress(uri),
      lastSync == null ? '尚未同步过' : '上次同步：${_formatTime(lastSync)}',
    ].join(' · ');
  }

  static String _formatTime(DateTime time) =>
      '${time.year}/${_two(time.month)}/${_two(time.day)} '
      '${_two(time.hour)}:${_two(time.minute)}';

  static String _formatRecentTime(DateTime time) =>
      '${_two(time.month)}-${_two(time.day)} ${_two(time.hour)}:${_two(time.minute)}';

  static String _two(int value) => value.toString().padLeft(2, '0');
}
