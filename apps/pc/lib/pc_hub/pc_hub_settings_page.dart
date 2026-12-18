import 'dart:async';
import 'dart:io';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/device/pc_device_registry.dart';
import 'package:auto_call_pc/pc_hub/device/pc_network_info.dart';
import 'package:auto_call_pc/pc_hub/device/pc_pairing_qr_panel.dart';
import 'package:auto_call_pc/pc_hub/pc_font_loader.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_mdns.dart';
import 'package:auto_call_pc/pc_hub/pc_eye_care_color_picker.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_ui_state.dart';
import 'package:auto_call_pc/pc_hub/pc_product_info.dart';
import 'package:auto_call_pc/pc_hub/security/pc_security_controller.dart';
import 'package:auto_call_pc/pc_hub/security/pc_security_settings_card.dart';
import 'package:auto_call_pc/pc_hub/storage/pc_hub_config.dart';
import 'package:auto_call_pc/pc_hub/wps/wps_token_store.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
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
    this.uiState,
    this.onUiStateChanged,
    this.onLocalNameChanged,
    this.security,
    this.wpsTokenStore,
  });

  final PcHubServer server;
  final PcHubMdnsBroadcaster? mdns;
  final bool starting;
  final String? startError;

  /// 安全控制器；为空时不显示安全设置卡（测试可省略）。
  final PcSecurityController? security;

  /// WPS 接入 Token 存储；为空时使用默认安全存储（测试可注入）。
  final WpsApiTokenStore? wpsTokenStore;

  /// 当前界面偏好（字体/缩放等）；为空时使用默认值。
  final PcHubUiState? uiState;

  /// 界面偏好变更回调；主页据此立即应用并持久化。
  final ValueChanged<PcHubUiState>? onUiStateChanged;

  /// 本机名称保存后回调；主页据此重启 mDNS / 更新 UDP 响应。
  final Future<void> Function()? onLocalNameChanged;

  @override
  State<PcHubSettingsPage> createState() => _PcHubSettingsPageState();
}

class _PcHubSettingsPageState extends State<PcHubSettingsPage> {
  Timer? _timer;
  late PcHubUiState _ui;
  late final TextEditingController _nameController;
  String? _fontError;
  String? _lanIp;
  bool _rotatingPairingCode = false;
  bool _backingUp = false;
  late final WpsApiTokenStore _wpsStore;
  String? _wpsToken;
  bool _wpsBusy = false;

  @override
  void initState() {
    super.initState();
    _ui = widget.uiState ?? PcHubUiState.empty;
    _nameController = TextEditingController(text: widget.server.serverName);
    _wpsStore = widget.wpsTokenStore ?? WpsApiTokenStore();
    unawaited(_loadWpsToken());
    unawaited(_refreshLanIp());
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant PcHubSettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.uiState != null) _ui = widget.uiState!;
  }

  void _update(PcHubUiState next) {
    setState(() => _ui = next);
    widget.onUiStateChanged?.call(next);
  }

  Future<void> _loadWpsToken() async {
    final String? token = await _wpsStore.load();
    if (!mounted) return;
    setState(() => _wpsToken = token);
    widget.server.wpsToken = token;
  }

  Future<void> _enableWps() async {
    setState(() => _wpsBusy = true);
    try {
      final String token = await _wpsStore.rotate();
      if (!mounted) return;
      setState(() => _wpsToken = token);
      widget.server.wpsToken = token;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已启用 WPS 接入，请复制 Token 填入插件')),
      );
    } finally {
      if (mounted) setState(() => _wpsBusy = false);
    }
  }

  Future<void> _disableWps() async {
    setState(() => _wpsBusy = true);
    try {
      await _wpsStore.clear();
      if (!mounted) return;
      setState(() => _wpsToken = null);
      widget.server.wpsToken = null;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已关闭 WPS 接入')));
    } finally {
      if (mounted) setState(() => _wpsBusy = false);
    }
  }

  Future<void> _rotateWpsToken() async {
    setState(() => _wpsBusy = true);
    try {
      final String token = await _wpsStore.rotate();
      if (!mounted) return;
      setState(() => _wpsToken = token);
      widget.server.wpsToken = token;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已重新生成 Token，请更新插件配置')));
    } finally {
      if (mounted) setState(() => _wpsBusy = false);
    }
  }

  Future<void> _copyWpsToken() async {
    final String? token = _wpsToken;
    if (token == null) return;
    await Clipboard.setData(ClipboardData(text: token));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Token 已复制')));
  }

  static String _maskToken(String token) {
    if (token.length <= 8) return '****';
    return '${token.substring(0, 4)}…${token.substring(token.length - 4)}';
  }

  /// 打开自绘取色器选择护眼背景色；选中后自动开启护眼。
  Future<void> _pickEyeCareColor() async {
    final int? picked = await showPcEyeCareColorPicker(
      context,
      initialColor: _ui.eyeCareColor,
    );
    if (picked == null || !mounted) return;
    _update(_ui.copyWith(eyeCareColor: picked, eyeCareEnabled: true));
  }

  Future<void> _pickFont() async {
    const XTypeGroup group = XTypeGroup(
      label: '字体文件',
      extensions: <String>['ttf', 'otf'],
    );
    final XFile? file = await openFile(
      acceptedTypeGroups: const <XTypeGroup>[group],
    );
    if (file == null || !mounted) return;
    final bool ok = await loadPcCustomFont(file.path);
    if (!mounted) return;
    if (ok) {
      setState(() => _fontError = null);
      _update(
        _ui.copyWith(
          dataFontFamily: kCustomFontFamily,
          customFontPath: file.path,
        ),
      );
    } else {
      setState(() => _fontError = '字体加载失败，请选择有效的 ttf/otf 文件');
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _refreshLanIp() async {
    final String? ip = await localIpv4();
    if (!mounted) return;
    setState(() => _lanIp = ip);
  }

  Future<void> _saveLocalName() async {
    await widget.server.deviceRegistry.setLocalName(_nameController.text);
    await widget.onLocalNameChanged?.call();
    if (!mounted) return;
    _nameController.text = widget.server.serverName;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('本机名称已保存：${widget.server.serverName}')),
    );
  }

  Future<void> _copyPairingCode() async {
    await Clipboard.setData(ClipboardData(text: widget.server.pairingCode));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('配对码已复制')));
  }

  /// 手动刷新配对码：生成新码并持久化，展示 Loading 与结果提示。
  Future<void> _rotatePairingCode() async {
    if (_rotatingPairingCode) return;
    setState(() => _rotatingPairingCode = true);
    try {
      await widget.server.rotatePairingCode();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('配对码已刷新')));
    } finally {
      if (mounted) setState(() => _rotatingPairingCode = false);
    }
  }

  String _pairingPayload() {
    return PairingPayload(
      serverId: widget.server.serverId,
      name: widget.server.serverName,
      host: _lanIp ?? '127.0.0.1',
      port: widget.server.port,
      code: widget.server.pairingCode,
    ).encode();
  }

  Future<void> _pickStorageLocation() async {
    final String? dir = await getDirectoryPath(confirmButtonText: '选择此目录');
    if (dir == null || !mounted) return;
    final String newPath = <String>[
      dir,
      'autocall.db',
    ].join(Platform.pathSeparator);
    final String? current = widget.server.storagePath;
    if (current != null &&
        File(current).absolute.path == File(newPath).absolute.path) {
      return;
    }
    await PcHubConfig.updateDbPath(newPath);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('存储位置已保存，重启 Hub 后生效（旧库不会自动搬移）')),
    );
  }

  Future<void> _backupNow() async {
    if (_backingUp) return;
    final DateTime now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    final String stamp =
        '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}';
    final FileSaveLocation? location = await getSaveLocation(
      suggestedName: '外呼助手电脑端_备份_$stamp.db',
      acceptedTypeGroups: const <XTypeGroup>[
        XTypeGroup(label: 'SQLite 备份', extensions: <String>['db']),
      ],
    );
    if (location == null || !mounted) return;
    setState(() => _backingUp = true);
    try {
      final String saved = await widget.server.backupStorage(location.path);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('备份完成：$saved')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('备份失败：$error')));
    } finally {
      if (mounted) setState(() => _backingUp = false);
    }
  }

  Widget _buildStorageCard(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String path = widget.server.storagePath ?? '当前存储不支持数据库备份';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('存储与备份', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            SelectableText('数据库：$path'),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: <Widget>[
                OutlinedButton.icon(
                  onPressed: _pickStorageLocation,
                  icon: const Icon(Icons.folder_open),
                  label: const Text('更改位置（重启生效）'),
                ),
                FilledButton.icon(
                  onPressed: _backingUp ? null : _backupNow,
                  icon: const Icon(Icons.backup_outlined),
                  label: Text(_backingUp ? '备份中…' : '立即备份'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '本地库为 SQLite 明文文件；备份是一致性快照，含个人信息，请使用 BitLocker 等磁盘加密并妥善保管。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWpsCard(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool enabled = _wpsToken != null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('WPS 表格接入', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              '允许本机 WPS 表格把选中号码提交为拨号任务。仅本机回环可用，'
              '请求需携带 Authorization: Bearer <Token>；插件只选号与提交，不管理拨号队列。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                const SizedBox(width: 80, child: Text('接口地址')),
                Expanded(
                  child: SelectableText(
                    'http://127.0.0.1:${widget.server.port}'
                    '${ConsoleApi.actionPath}\n'
                    'http://127.0.0.1:${widget.server.port}'
                    '${ConsoleApi.devicesPath}',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                const SizedBox(width: 80, child: Text('接入 Token')),
                Expanded(
                  child: SelectableText(
                    enabled ? _maskToken(_wpsToken!) : '未启用',
                    style: TextStyle(color: enabled ? null : Colors.orange),
                  ),
                ),
                IconButton(
                  tooltip: '复制 Token',
                  onPressed: enabled ? () => unawaited(_copyWpsToken()) : null,
                  icon: const Icon(Icons.copy, size: 18),
                ),
                IconButton(
                  tooltip: '重新生成 Token',
                  onPressed: _wpsBusy
                      ? null
                      : () => unawaited(_rotateWpsToken()),
                  icon: _wpsBusy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh, size: 18),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: <Widget>[
                FilledButton.icon(
                  onPressed: _wpsBusy
                      ? null
                      : (enabled
                            ? () => unawaited(_disableWps())
                            : () => unawaited(_enableWps())),
                  icon: Icon(enabled ? Icons.link_off : Icons.link),
                  label: Text(enabled ? '关闭 WPS 接入' : '启用 WPS 接入'),
                ),
                OutlinedButton.icon(
                  onPressed: () => unawaited(_copyWpsToken()),
                  icon: const Icon(Icons.copy),
                  label: const Text('复制 Token'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIdentityCard(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String code = _formatPairingCode(widget.server.pairingCode);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('本机与配对', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                const SizedBox(width: 80, child: Text('本机名称')),
                Expanded(
                  child: TextField(
                    controller: _nameController,
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: '例如：办公室电脑',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => unawaited(_saveLocalName()),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: () => unawaited(_saveLocalName()),
                  child: const Text('保存'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                const SizedBox(width: 80, child: Text('局域网 IP')),
                Expanded(
                  child: SelectableText(
                    _lanIp ?? '未检测到局域网 IPv4，请确认已连接 WiFi/网线',
                    style: TextStyle(
                      color: _lanIp == null ? Colors.orange : null,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '刷新 IP',
                  onPressed: () => unawaited(_refreshLanIp()),
                  icon: const Icon(Icons.refresh, size: 18),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                const SizedBox(width: 80, child: Text('配对码：')),
                SelectableText(
                  code,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    letterSpacing: 4,
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: '复制配对码',
                  onPressed: () => unawaited(_copyPairingCode()),
                  icon: const Icon(Icons.copy, size: 18),
                ),
                IconButton(
                  tooltip: '刷新配对码',
                  onPressed: _rotatingPairingCode
                      ? null
                      : () => unawaited(_rotatePairingCode()),
                  icon: _rotatingPairingCode
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh, size: 18),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                PcPairingQrPanel(payload: _pairingPayload()),
                const SizedBox(width: 20),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('手机配对步骤'),
                      SizedBox(height: 8),
                      Text('① 手机与电脑连接同一局域网'),
                      Text('② 打开手机「同步」页，扫码或搜索本机'),
                      Text('③ 也可手动填写上方 IP 和 6 位配对码'),
                      Text('④ 首次连接请在电脑端点击「同意并信任」'),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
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

  /// 界面与字体设置卡片（字体、字号、整体缩放）。
  Widget _buildUiSettingsCard(BuildContext context) {
    final Map<String, String> fontOptions = <String, String>{
      '': '系统默认',
      '微软雅黑': '微软雅黑',
      '宋体': '宋体',
      '黑体': '黑体',
      '等线': '等线',
      'Segoe UI': 'Segoe UI',
      'Arial': 'Arial',
      if (_ui.dataFontFamily == kCustomFontFamily) kCustomFontFamily: '自定义字体',
    };
    final String fontValue = fontOptions.containsKey(_ui.dataFontFamily)
        ? _ui.dataFontFamily
        : '';
    const List<double> scales = <double>[0.5, 0.75, 0.9, 1.0, 1.1, 1.25];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('界面与字体', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                const SizedBox(width: 64, child: Text('表格字体')),
                const SizedBox(width: 12),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      border: Border.all(color: const Color(0xFFD0D5DD)),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: fontValue,
                        isExpanded: true,
                        items: <DropdownMenuItem<String>>[
                          for (final MapEntry<String, String> entry
                              in fontOptions.entries)
                            DropdownMenuItem<String>(
                              value: entry.key,
                              child: Text(entry.value),
                            ),
                        ],
                        onChanged: (String? value) {
                          if (value == null) return;
                          _update(_ui.copyWith(dataFontFamily: value));
                        },
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _pickFont,
                  icon: const Icon(Icons.font_download_outlined, size: 18),
                  label: const Text('导入字体文件…'),
                ),
              ],
            ),
            if (_ui.customFontPath != null && _ui.customFontPath!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 76),
                child: Text(
                  '已导入：${_ui.customFontPath}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF667085),
                  ),
                ),
              ),
            if (_fontError != null)
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 76),
                child: Text(
                  _fontError!,
                  style: const TextStyle(color: Colors.red, fontSize: 12),
                ),
              ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                const SizedBox(width: 64, child: Text('字号')),
                Expanded(
                  child: Slider(
                    min: 10,
                    max: 20,
                    divisions: 20,
                    value: _ui.dataFontSize.clamp(10.0, 20.0),
                    label: _ui.dataFontSize.toStringAsFixed(1),
                    onChanged: (double value) => _update(
                      _ui.copyWith(
                        dataFontSize: (value * 2).roundToDouble() / 2,
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 44,
                  child: Text(
                    _ui.dataFontSize.toStringAsFixed(1),
                    textAlign: TextAlign.right,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const SizedBox(width: 64, child: Text('界面缩放')),
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: <Widget>[
                      for (final double scale in scales)
                        ChoiceChip(
                          label: Text('${(scale * 100).round()}%'),
                          selected: (_ui.uiScale - scale).abs() < 0.001,
                          onSelected: (_) =>
                              _update(_ui.copyWith(uiScale: scale)),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                const SizedBox(width: 64, child: Text('记录行数')),
                const SizedBox(width: 12),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      border: Border.all(color: const Color(0xFFD0D5DD)),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        value: _ui.recordsMaxLines,
                        isExpanded: true,
                        items: <DropdownMenuItem<int>>[
                          for (final int lines in const <int>[
                            5,
                            10,
                            15,
                            20,
                            30,
                          ])
                            DropdownMenuItem<int>(
                              value: lines,
                              child: Text('$lines 行'),
                            ),
                        ],
                        onChanged: (int? value) {
                          if (value == null) return;
                          _update(_ui.copyWith(recordsMaxLines: value));
                        },
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '跟进记录单元格最多显示行数，超出可悬停滚动。',
                    style: TextStyle(fontSize: 12, color: Color(0xFF667085)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF9FAFB),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '预览：示例客户 13800000000',
                style: TextStyle(
                  fontSize: _ui.dataFontSize,
                  fontFamily: _ui.dataFontFamily.isEmpty
                      ? null
                      : _ui.dataFontFamily,
                  color: const Color(0xFF1F2937),
                ),
              ),
            ),
            const Divider(height: 24),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _ui.showGridBorders,
              onChanged: (bool value) =>
                  _update(_ui.copyWith(showGridBorders: value)),
              title: const Text('显示表格边框'),
              subtitle: const Text('为数据单元格增加 1px 网格线，呈现 Excel 式网格'),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _ui.eyeCareEnabled,
              onChanged: (bool value) =>
                  _update(_ui.copyWith(eyeCareEnabled: value)),
              title: const Text('护眼模式'),
              subtitle: const Text('页面与表格数据区使用柔和底色'),
            ),
            Row(
              children: <Widget>[
                const SizedBox(width: 64, child: Text('护眼底色')),
                const SizedBox(width: 12),
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: Color(_ui.eyeCareColor),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFD0D5DD)),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  '#${(_ui.eyeCareColor & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
                  style: const TextStyle(fontSize: 12.5),
                ),
                const SizedBox(width: 12),
                OutlinedButton.icon(
                  onPressed: _pickEyeCareColor,
                  icon: const Icon(Icons.palette_outlined, size: 18),
                  label: const Text('预设 / 取色'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAboutCard(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '关于${PcProductInfo.displayName}',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              PcProductInfo.displayName,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(PcProductInfo.englishName),
            const SizedBox(height: 4),
            Text(
              PcProductInfo.subtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Text('版本：${PcProductInfo.version}'),
          ],
        ),
      ),
    );
  }

  static String _formatPairingCode(String code) {
    if (code.length != 6) return code;
    return '${code.substring(0, 3)} ${code.substring(3)}';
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
          if (widget.security != null) ...<Widget>[
            PcSecuritySettingsCard(
              controller: widget.security!,
              autoLockMinutes: _ui.autoLockMinutes,
              onAutoLockChanged: (int minutes) =>
                  _update(_ui.copyWith(autoLockMinutes: minutes)),
            ),
            const SizedBox(height: 16),
          ],
          _buildIdentityCard(context),
          const SizedBox(height: 16),
          _buildUiSettingsCard(context),
          const SizedBox(height: 16),
          _buildStorageCard(context),
          const SizedBox(height: 16),
          _buildWpsCard(context),
          const SizedBox(height: 16),
          _buildAboutCard(context),
          const SizedBox(height: 16),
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
                    '配对码：${_formatPairingCode(server.pairingCode)}',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 4),
                  SelectableText(
                    '已配对设备：${server.deviceRegistry.records.where((PcDeviceRecord item) => item.isTrusted && !item.isBlacklisted).length} 台 / 设备令牌：按设备独立保存',
                  ),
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
                  const Text('3. 输入上方 6 位配对码，首次连接需在 PC 端同意授权。'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
