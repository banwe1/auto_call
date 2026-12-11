import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/contact_dedupe.dart';
import 'package:auto_call_pc/pc_hub/contact_grid.dart';
import 'package:auto_call_pc/pc_hub/contact_grid_adapter.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_credentials.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_mdns.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_settings_page.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_storage.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_ui_state.dart';
import 'package:auto_call_pc/pc_hub/pc_xlsx_file_gateway.dart';
import 'package:auto_call_pc/pc_hub/pc_xlsx_fixed_template.dart';
import 'package:auto_call_pc/pc_hub/pc_xlsx_parser.dart';
import 'package:auto_call_pc/pc_hub/tsv_paste.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';

/// 回收站列表显示的删除时间（本地时区，精确到分钟）。
String _formatDeletedAt(DateTime value) {
  final DateTime local = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}

/// 启动前先恢复 PC Hub 凭据，保证配对码与 token 跨重启稳定。
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final PcHubCredentials credentials = await loadOrCreatePcHubCredentials(
    SecurePcHubCredentialStore(),
  );
  runApp(PcHubApp(credentials: credentials));
}

/// 应用根组件。
class PcHubApp extends StatelessWidget {
  const PcHubApp({super.key, this.credentials});

  /// PC Hub 长期凭据；测试可不传，由服务自行生成。
  final PcHubCredentials? credentials;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Auto Call PC Hub',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      home: PcHubHomePage(credentials: credentials),
    );
  }
}

/// PC Hub 主页：启动服务、展示配对信息、管理客户、导入导出固定模板。
class PcHubHomePage extends StatefulWidget {
  const PcHubHomePage({
    super.key,
    this.server,
    this.credentials,
    this.storeFile,
    this.fileGateway,
    this.uiStateFile,
    this.autoStart = true,
  });

  /// 可注入的服务实例（测试用）；为空时按默认路径创建。
  final PcHubServer? server;

  /// 持久化凭据（token / 配对码）；为空时服务自己随机生成（测试用）。
  final PcHubCredentials? credentials;

  /// 持久化文件路径（默认 `Documents/auto_call/pc_hub_store.json`）。
  final File? storeFile;

  /// 文件选择器（测试可注入 fake）；为空时用系统对话框。
  final PcXlsxFileGateway? fileGateway;

  /// 表格外观状态文件（默认 `Documents/auto_call/pc_hub_ui_state.json`）。
  final File? uiStateFile;

  /// 是否在 initState 中启动服务（测试可关闭）。
  final bool autoStart;

  @override
  State<PcHubHomePage> createState() => _PcHubHomePageState();
}

class _PcHubHomePageState extends State<PcHubHomePage> {
  late final PcHubServer _server;

  bool _starting = true;
  String? _error;
  String _query = '';
  bool _filterRowVisible = false;
  PcHubMdnsBroadcaster? _mdns;

  final GlobalKey<ContactGridState> _gridKey = GlobalKey<ContactGridState>();
  final Map<String, CustomerContact> _pendingEdits =
      <String, CustomerContact>{};
  Timer? _flushTimer;

  /// 回收站对话框的刷新句柄；关闭后置 null，撤销恢复时用它同步列表。
  StateSetter? _trashDialogRefresh;

  late final FilePcHubUiStateStorage _uiStorage;
  PcHubUiState _viewState = PcHubUiState.empty;
  Timer? _viewStateTimer;
  bool _viewStateDirty = false;

  /// 快捷键说明（帮助对话框按两列渲染）。
  static const List<List<String>> _shortcutRows = <List<String>>[
    <String>['Ctrl + Z', '撤销最近一步：单元格编辑 / 删除 / 恢复 / 查重合并'],
    <String>['双击行', '打开编辑弹窗'],
    <String>['点击列标题', '排序：升序 → 降序 → 取消'],
    <String>['Shift / Ctrl + 点列标题', '多列排序，后点的作为次级条件'],
    <String>['Ctrl + C / Ctrl + V', '复制、粘贴单元格（表格内置）'],
    <String>['Ctrl + A', '选中整块单元格区域（表格内置）'],
    <String>['粘贴表格', '先在 Excel 复制一块区域，再点此按钮导入'],
    <String>['筛选', '打开每列下方的筛选行；类型列支持多选'],
    <String>['搜索框', '姓名 / 电话 / 标签 / 类型 / 备注 模糊匹配，与列筛选叠加'],
  ];

  @override
  void initState() {
    super.initState();
    final String base = _defaultBaseDir();
    final File store =
        widget.storeFile ?? File(_join(base, 'pc_hub_store.json'));
    _server =
        widget.server ??
        PcHubServer(
          storage: FilePcHubStorage(store),
          token: widget.credentials?.token,
          pairingCode: widget.credentials?.pairingCode,
        );
    _uiStorage = FilePcHubUiStateStorage.atPath(
      widget.uiStateFile ?? File(_join(base, 'pc_hub_ui_state.json')),
    );
    unawaited(_loadViewState());
    if (widget.autoStart) {
      unawaited(_startServer());
    } else {
      _starting = false;
    }
  }

  @override
  void dispose() {
    _flushTimer?.cancel();
    _viewStateTimer?.cancel();
    if (_viewStateDirty) unawaited(_saveViewState());
    final PcHubMdnsBroadcaster? mdns = _mdns;
    if (mdns != null) unawaited(mdns.stop());
    unawaited(_stopServer());
    super.dispose();
  }

  /// 关闭前先把防抖中的表格编辑落库，避免丢最后一次修改。
  Future<void> _stopServer() async {
    await _flushPendingEdits();
    await _server.stop();
  }

  Future<void> _startServer() async {
    try {
      await _server.start();
      await _startMdns();
      if (mounted) setState(() => _starting = false);
    } catch (error) {
      if (mounted) {
        setState(() {
          _starting = false;
          _error = '$error';
        });
      }
    }
  }

  Future<void> _startMdns() async {
    final PcHubMdnsBroadcaster mdns = PcHubMdnsBroadcaster(
      port: _server.port,
      attributes: <String, String>{
        'protocol': '${SyncProtocol.version}',
        'path': SyncProtocol.healthPath,
      },
    );
    await mdns.start(SyncProtocol.serviceType);
    _mdns = mdns;
  }

  static String _defaultBaseDir() {
    final String home =
        Platform.environment['USERPROFILE'] ??
        Platform.environment['HOME'] ??
        Directory.current.path;
    return _join(_join(home, 'Documents'), 'auto_call');
  }

  static String _join(String a, String b) =>
      <String>[a, b].join(Platform.pathSeparator);

  /// 搜索过滤 + 默认排序：按「下次联系」升序，无联系时间的排最后。
  List<CustomerContact> _filtered(List<CustomerContact> all) {
    final String query = _query.trim().toLowerCase();
    final List<CustomerContact> result = <CustomerContact>[];
    for (final CustomerContact contact in all) {
      if (query.isEmpty) {
        result.add(contact);
        continue;
      }
      final String haystack =
          '${contact.name} ${contact.phone} ${contact.phone2 ?? ''} '
                  '${contact.tag} ${contact.note['type'] ?? ''} '
                  '${contact.note['remark'] ?? ''}'
              .toLowerCase();
      if (haystack.contains(query)) result.add(contact);
    }
    result.sort(ContactGridAdapter.compareByNextContact);
    return result;
  }

  /// 打开 Hub 设置页（端口 / 配对码 / mDNS / 持久化状态）。
  Future<void> _openSettings() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext ctx) => PcHubSettingsPage(
          server: _server,
          mdns: _mdns,
          starting: _starting,
          startError: _error,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// 表格单元格变化：先攒在内存，300ms 内合并一次广播与落盘。
  void _handleContactChanged(CustomerContact contact) {
    _pendingEdits[contact.uid] = contact;
    _flushTimer?.cancel();
    _flushTimer = Timer(const Duration(milliseconds: 300), () {
      unawaited(_flushPendingEdits());
    });
  }

  Future<void> _flushPendingEdits() async {
    _flushTimer?.cancel();
    _flushTimer = null;
    if (_pendingEdits.isEmpty) return;
    final List<CustomerContact> contacts = _pendingEdits.values.toList(
      growable: false,
    );
    _pendingEdits.clear();
    await _server.upsertMany(contacts);
  }

  /// 读取表格外观状态；读失败按默认值继续，不影响联系人数据。
  Future<void> _loadViewState() async {
    final PcHubUiState state = await _uiStorage.load();
    if (!mounted) return;
    setState(() {
      _viewState = state;
      _filterRowVisible = state.showFilterRow;
    });
  }

  /// 网格排序 / 列移动变化：更新内存状态并延后 300ms 落盘，避免连续拖拽写盘。
  void _handleViewStateChanged(PcHubUiState next) {
    if (next == _viewState) return;
    setState(() => _viewState = next);
    _markViewStateDirty();
  }

  void _markViewStateDirty() {
    _viewStateDirty = true;
    _viewStateTimer?.cancel();
    _viewStateTimer = Timer(const Duration(milliseconds: 300), () {
      unawaited(_saveViewState());
    });
  }

  Future<void> _saveViewState() async {
    _viewStateTimer?.cancel();
    _viewStateTimer = null;
    if (!_viewStateDirty) return;
    _viewStateDirty = false;
    try {
      await _uiStorage.save(_viewState);
    } catch (_) {
      // 只是界面偏好：写盘失败不打断业务，下次状态变化时会重试。
    }
  }

  /// 切换列筛选行（每列下方一行筛选控件）。
  void _handleToggleFilterRow() {
    final bool visible = !_filterRowVisible;
    _gridKey.currentState?.setShowColumnFilter(visible);
    setState(() {
      _filterRowVisible = visible;
      _viewState = _viewState.copyWith(showFilterRow: visible);
    });
    _markViewStateDirty();
  }

  void _handleClearFilters() {
    _gridKey.currentState?.clearColumnFilters();
    _toast('已清除列筛选');
  }

  void _handleAddRow() {
    if (_starting) return;
    _gridKey.currentState?.addDraftRow();
  }

  /// 撤销最近一步（单元格编辑 / 删除 / 恢复 / 查重合并）。
  Future<void> _handleUndo() async {
    final ContactGridState? grid = _gridKey.currentState;
    if (grid == null || !grid.canUndo) {
      _toast('没有可撤销的操作');
      return;
    }
    final String label = grid.nextUndoLabel ?? '上一步';
    final bool done = await grid.undoAsync();
    if (!done) {
      _toast('没有可撤销的操作');
      return;
    }
    _toast('已撤销：$label');
  }

  /// 重建一条记录：`copyWith` 无法把 `deletedAt` 清回 null，只能整对象重造。
  CustomerContact _rebuild(
    CustomerContact source, {
    required int version,
    required DateTime at,
    bool deleted = false,
  }) {
    return CustomerContact(
      uid: source.uid,
      name: source.name,
      phone: source.phone,
      phone2: source.phone2,
      tag: source.tag,
      rating: source.rating,
      createdAt: source.createdAt,
      note: source.note,
      version: version,
      updatedAt: at,
      deletedAt: deleted ? at : null,
    );
  }

  /// 把 [snapshot] 里的记录恢复到操作前的内容。
  ///
  /// 版本号取「当前存储版本 + 1」：删除会写墓碑(+1)、合并会写更高版本，
  /// 回退若沿用快照里的旧版本，会被同步引擎判为更旧而被覆盖。
  Future<void> _revertSnapshot(Map<String, CustomerContact> snapshot) async {
    if (snapshot.isEmpty) return;
    final DateTime now = DateTime.now();
    final List<CustomerContact> restored = snapshot.values
        .map(
          (CustomerContact before) => _rebuild(
            before,
            version: (_server.recordOf(before.uid)?.version ?? 0) + 1,
            at: now,
          ),
        )
        .toList(growable: false);
    await _server.upsertMany(restored);
    if (!mounted) return;
    setState(() {});
    _refreshTrashDialog();
  }

  /// 把一步业务操作压入网格的撤销栈（网格未挂载时忽略）。
  void _pushUndo(String label, Future<void> Function() revert) {
    _gridKey.currentState?.pushOperationUndo(label: label, revert: revert);
  }

  /// 回收站对话框若还开着，让它重新读一次软删除列表。
  void _refreshTrashDialog() {
    final StateSetter? refresh = _trashDialogRefresh;
    if (refresh != null) refresh(() {});
  }

  /// 从剪贴板粘贴 Excel / 在线表格的一整块内容（制表符分隔）。
  ///
  /// 列顺序：姓名 / 电话1 / 电话2 / 类型 / 标签 / 备注 / 联系时间 / 间隔(天)；
  /// 同电话的已有记录按更新处理，电话为空的行跳过。
  Future<void> _handlePasteRows() async {
    if (_starting) return;
    final ClipboardData? data = await Clipboard.getData(Clipboard.kTextPlain);
    final List<List<String>> rows = TsvPaste.parse(data?.text ?? '');
    if (rows.isEmpty) {
      _toast('剪贴板没有可粘贴的表格内容，请先在 Excel 里复制一块区域');
      return;
    }
    final TsvPasteResult result = TsvPaste.toContacts(
      rows,
      existing: _server.records,
      now: DateTime.now(),
    );
    if (result.contacts.isEmpty) {
      _toast('这 ${rows.length} 行都缺少电话，未写入');
      return;
    }
    await _flushPendingEdits();
    await _server.upsertMany(result.contacts);
    if (mounted) setState(() {});
    final String skipped = result.skipped > 0
        ? '，跳过 ${result.skipped} 条（无电话）'
        : '';
    _toast('粘贴完成：新增 ${result.added} 条，更新 ${result.updated} 条$skipped');
  }

  Future<void> _handleDeleteSelected() async {
    final List<CustomerContact> selected =
        _gridKey.currentState?.checkedContacts ?? const <CustomerContact>[];
    if (selected.isEmpty) {
      _toast('请先勾选要删除的行');
      return;
    }
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('删除选中客户'),
        content: Text('确认删除选中的 ${selected.length} 位客户？会写入删除标记并参与同步。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _flushPendingEdits();
    // 删除前的完整快照：撤销时按 UID 写回，版本号在回退时再抬高。
    final Map<String, CustomerContact> before = <String, CustomerContact>{
      for (final CustomerContact contact in selected)
        contact.uid: _server.recordOf(contact.uid) ?? contact,
    };
    for (final CustomerContact contact in selected) {
      await _server.delete(contact.uid);
    }
    _gridKey.currentState?.removeDrafts(
      selected.map((CustomerContact contact) => contact.uid),
    );
    if (mounted) setState(() {});
    _pushUndo('删除客户', () => _revertSnapshot(before));
    _toast('已删除 ${selected.length} 位客户');
  }

  /// 回收站：查看软删除记录并逐条恢复。
  Future<void> _openRecycleBin() async {
    if (_starting) return;
    await _flushPendingEdits();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setDialogState) {
          _trashDialogRefresh = setDialogState;
          final List<CustomerContact> deleted = _server.deletedRecords;
          return AlertDialog(
            title: Text('回收站（${deleted.length} 条）'),
            content: SizedBox(
              width: 520,
              height: 360,
              child: deleted.isEmpty
                  ? const Center(child: Text('回收站是空的'))
                  : ListView.separated(
                      itemCount: deleted.length,
                      separatorBuilder: (BuildContext _, int _) =>
                          const Divider(height: 1),
                      itemBuilder: (BuildContext itemCtx, int index) {
                        final CustomerContact contact = deleted[index];
                        final String name = contact.name.trim();
                        final String label = name.isEmpty
                            ? contact.phone
                            : '$name（${contact.phone}）';
                        final String subtitle =
                            '删除于 ${_formatDeletedAt(contact.deletedAt ?? contact.updatedAt)}'
                            ' · ${contact.tag}';
                        return ListTile(
                          dense: true,
                          title: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: TextButton(
                            onPressed: () =>
                                _restoreFromTrash(contact, setDialogState),
                            child: const Text('恢复'),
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
          );
        },
      ),
    );
    _trashDialogRefresh = null;
    if (mounted) setState(() {});
  }

  /// 恢复一条记录：清删除标记、版本 +1，表格行随数据源自动回填。
  ///
  /// 同号已有活跃记录时先提示（多为查重合并后又把重复项恢复了），
  /// 用户确认才继续，避免悄悄产生同号重复。
  Future<void> _restoreFromTrash(
    CustomerContact contact,
    StateSetter setDialogState,
  ) async {
    final CustomerContact? active = ContactDedupe.findActiveByPhone(
      _server.records,
      contact.phone,
    );
    if (active != null) {
      final String activeName = active.name.trim();
      final bool? proceed = await showDialog<bool>(
        context: context,
        builder: (BuildContext ctx) => AlertDialog(
          title: const Text('该号码已有活跃客户'),
          content: Text(
            '「${activeName.isEmpty ? active.phone : activeName}」正在使用 '
            '${active.phone}。\n'
            '继续恢复会出现两条同号记录，可再用「查重合并」处理。',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('继续恢复'),
            ),
          ],
        ),
      );
      if (proceed != true) return;
      if (!mounted) return;
    }
    await _server.restore(contact.uid);
    // 恢复的撤销 = 重新写一条墓碑：版本在回退时按当前值 +1。
    _pushUndo('恢复客户', () async {
      final CustomerContact? current = _server.recordOf(contact.uid);
      if (current == null) return;
      await _server.upsertMany(<CustomerContact>[
        _rebuild(
          current,
          version: current.version + 1,
          at: DateTime.now(),
          deleted: true,
        ),
      ]);
      if (mounted) setState(() {});
      _refreshTrashDialog();
    });
    if (!mounted) return;
    setDialogState(() {});
    setState(() {});
    final String name = contact.name.trim();
    _toast('已恢复 ${name.isEmpty ? contact.phone : name}');
  }

  /// 按电话查重合并：保留每组最新一条，其余写软删除标记并参与同步。
  Future<void> _handleDedupe() async {
    if (_starting) return;
    final List<DedupeGroup> groups = ContactDedupe.scan(_server.records);
    if (groups.isEmpty) {
      _toast('没有发现重复电话');
      return;
    }
    final int duplicateCount = groups.fold<int>(
      0,
      (int sum, DedupeGroup group) => sum + group.duplicates.length,
    );
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('查重合并'),
        content: Text(
          '发现 ${groups.length} 组重复电话，共 $duplicateCount 条会被合并。\n'
          '每组保留更新时间最新的一条，其余写删除标记并参与同步。',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('合并'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await _flushPendingEdits();
    final DateTime now = DateTime.now();
    // 合并前的快照（含被合并项）：撤销时按原内容写回并抬高版本。
    final Map<String, CustomerContact> before = <String, CustomerContact>{};
    for (final DedupeGroup group in groups) {
      for (final CustomerContact contact in <CustomerContact>[
        group.primary,
        ...group.duplicates,
      ]) {
        before[contact.uid] = _server.recordOf(contact.uid) ?? contact;
      }
    }
    final List<CustomerContact> merged = groups
        .map((DedupeGroup group) => ContactDedupe.merge(group, now: now))
        .toList(growable: false);
    final List<CustomerContact> removed = groups
        .expand(
          (DedupeGroup group) => ContactDedupe.tombstones(group, now: now),
        )
        .toList(growable: false);
    await _server.upsertMany(<CustomerContact>[...merged, ...removed]);
    if (mounted) setState(() {});
    _pushUndo('查重合并', () => _revertSnapshot(before));
    _toast(
      '合并 ${groups.length} 组：保留 ${merged.length} 条，标记删除 ${removed.length} 条',
    );
  }

  Future<void> _openEditor({CustomerContact? existing}) async {
    final CustomerContact? result = await showDialog<CustomerContact>(
      context: context,
      builder: (BuildContext ctx) => _ContactEditorDialog(existing: existing),
    );
    if (result == null) return;
    await _flushPendingEdits();
    await _server.upsert(result);
    if (mounted) setState(() {});
  }

  /// 用系统「打开文件」对话框选 xlsx，解析后走合并引擎落库。
  Future<void> _importTemplate() async {
    final PcXlsxFileGateway gateway =
        widget.fileGateway ?? const FileSelectorPcXlsxFileGateway();
    try {
      final String? path = await gateway.pickOpenXlsxPath();
      if (path == null) return; // 用户取消
      await _flushPendingEdits();
      final Uint8List bytes = await File(path).readAsBytes();
      final List<CustomerContact> contacts = PcXlsxParser.parse(bytes);
      if (contacts.isEmpty) {
        _toast('未从所选文件解析到联系人');
        return;
      }
      final CustomerMergeResult result = await _server.importContacts(contacts);
      if (mounted) setState(() {});
      _toast(
        '导入完成：保存 ${result.toSave.length} 条，本地待推送 ${result.toPush.length} 条',
      );
    } catch (error) {
      _toast('导入失败：$error');
    }
  }

  /// 用系统「另存为」对话框选路径；默认文件名带日期，用户可改。
  Future<void> _exportTemplate() async {
    final PcXlsxFileGateway gateway =
        widget.fileGateway ?? const FileSelectorPcXlsxFileGateway();
    try {
      final List<CustomerContact> records = _server.records;
      final Uint8List bytes = PcXlsxFixedTemplate.build(
        contacts: records,
        now: DateTime.now(),
      );
      final String? path = await gateway.pickSaveXlsxPath(
        _suggestedExportName(DateTime.now()),
      );
      if (path == null) return; // 用户取消
      final File target = File(path);
      await target.parent.create(recursive: true);
      await target.writeAsBytes(bytes);
      _toast('已导出 ${records.length} 条到：${target.path}');
    } catch (error) {
      _toast('导出失败：$error');
    }
  }

  /// 默认文件名：客户_20261211.xlsx（可在另存为对话框里改）。
  static String _suggestedExportName(DateTime at) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '客户_${at.year}${two(at.month)}${two(at.day)}.xlsx';
  }

  /// 快捷键与操作说明对话框。
  Future<void> _showShortcutsHelp() async {
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('快捷键与操作说明'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                for (final List<String> row in _shortcutRows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        SizedBox(
                          width: 200,
                          child: Text(
                            row.first,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        Expanded(child: Text(row.last)),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
                const Text(
                  '粘贴列顺序：姓名 / 电话1 / 电话2 / 类型 / 标签 / 备注 / 联系时间 / 间隔(天)；'
                  '电话相同的行会更新原有记录，缺电话的行跳过。',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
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

  @override
  Widget build(BuildContext context) {
    final List<CustomerContact> records = _filtered(_server.records);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Auto Call PC Hub'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Hub 设置',
            icon: const Icon(Icons.settings),
            onPressed: _openSettings,
          ),
          IconButton(
            tooltip: '快捷键与操作说明',
            icon: const Icon(Icons.help_outline),
            onPressed: _showShortcutsHelp,
          ),
          IconButton(
            tooltip: '刷新',
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(() {}),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _buildToolbar(context),
            const SizedBox(height: 12),
            Expanded(
              child: _starting
                  ? const Center(child: CircularProgressIndicator())
                  : ContactGrid(
                      key: _gridKey,
                      contacts: records,
                      // 搜索或列筛选激活时隐藏草稿行，避免空行混进结果。
                      showDrafts: _query.trim().isEmpty && !_filterRowVisible,
                      initialViewState: _viewState,
                      onViewStateChanged: _handleViewStateChanged,
                      onContactChanged: _handleContactChanged,
                      onEditRequested: (CustomerContact contact) =>
                          _openEditor(existing: contact),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildToolbar(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        TextField(
          decoration: const InputDecoration(
            isDense: true,
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.search),
            hintText: '搜索姓名 / 电话 / 类型 / 标签',
          ),
          onChanged: (String value) => setState(() => _query = value),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            FilledButton.icon(
              onPressed: _starting ? null : _handleAddRow,
              icon: const Icon(Icons.add),
              label: const Text('新增'),
            ),
            OutlinedButton.icon(
              onPressed: _starting ? null : _handleDeleteSelected,
              icon: const Icon(Icons.delete_outline),
              label: const Text('删除选中'),
            ),
            OutlinedButton.icon(
              onPressed: _starting ? null : _handlePasteRows,
              icon: const Icon(Icons.content_paste),
              label: const Text('粘贴表格'),
            ),
            OutlinedButton.icon(
              onPressed: _starting ? null : _handleDedupe,
              icon: const Icon(Icons.cleaning_services_outlined),
              label: const Text('查重合并'),
            ),
            OutlinedButton.icon(
              onPressed: _starting ? null : _openRecycleBin,
              icon: const Icon(Icons.restore_from_trash_outlined),
              label: const Text('回收站'),
            ),
            OutlinedButton.icon(
              onPressed: _starting ? null : _handleUndo,
              icon: const Icon(Icons.undo),
              label: const Text('撤销'),
            ),
            OutlinedButton.icon(
              onPressed: _starting ? null : _handleToggleFilterRow,
              icon: Icon(
                _filterRowVisible
                    ? Icons.filter_alt
                    : Icons.filter_alt_outlined,
              ),
              label: Text(_filterRowVisible ? '隐藏筛选' : '筛选'),
            ),
            if (_filterRowVisible)
              OutlinedButton.icon(
                onPressed: _handleClearFilters,
                icon: const Icon(Icons.filter_alt_off_outlined),
                label: const Text('清除筛选'),
              ),
            OutlinedButton.icon(
              onPressed: _importTemplate,
              icon: const Icon(Icons.file_upload_outlined),
              label: const Text('导入 Excel'),
            ),
            OutlinedButton.icon(
              onPressed: _exportTemplate,
              icon: const Icon(Icons.file_download_outlined),
              label: const Text('导出 Excel'),
            ),
          ],
        ),
      ],
    );
  }
}

/// 新增/编辑客户对话框；返回填好的 [CustomerContact]，取消时返回 null。
class _ContactEditorDialog extends StatefulWidget {
  const _ContactEditorDialog({this.existing});

  final CustomerContact? existing;

  @override
  State<_ContactEditorDialog> createState() => _ContactEditorDialogState();
}

class _ContactEditorDialogState extends State<_ContactEditorDialog> {
  static const List<String> _types = <String>['A', 'B', 'C', 'D', 'E'];

  /// 电话允许数字、前导 +、短横、括号与空格，长度 5–20。
  static final RegExp _phonePattern = RegExp(r'^[+0-9][0-9+\-() ]{4,19}$');

  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _phone2;
  late final TextEditingController _phone3;
  late final TextEditingController _tag;
  late final TextEditingController _remark;
  late final List<_RecordDraft> _records1;
  late final List<_RecordDraft> _records2;
  late final List<_RecordDraft> _records3;
  late String _type;
  String? _error;

  @override
  void initState() {
    super.initState();
    final CustomerContact? e = widget.existing;
    _name = TextEditingController(text: e?.name ?? '');
    _phone = TextEditingController(text: e?.phone ?? '');
    _phone2 = TextEditingController(text: e?.phone2 ?? '');
    _tag = TextEditingController(
      text: (e?.tag.isNotEmpty ?? false) ? e!.tag : '客户',
    );
    _remark = TextEditingController(text: '${e?.note['remark'] ?? ''}');
    _phone3 = TextEditingController(text: '${e?.note['phone3'] ?? ''}');
    _records1 = _draftsFrom(e?.note['records']);
    _records2 = _draftsFrom(e?.note['records2']);
    _records3 = _draftsFrom(e?.note['records3']);
    final String t = '${e?.note['type'] ?? ''}';
    _type = _types.contains(t) ? t : 'A';
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _phone2.dispose();
    _tag.dispose();
    _remark.dispose();
    _phone3.dispose();
    for (final _RecordDraft item in <_RecordDraft>[
      ..._records1,
      ..._records2,
      ..._records3,
    ]) {
      item.controller.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final String phone = _phone.text.trim();
    if (phone.isEmpty) {
      setState(() => _error = '电话1不能为空');
      return;
    }
    if (!_phonePattern.hasMatch(phone)) {
      setState(() => _error = '电话1只能含数字、+、-、括号和空格，5–20 位');
      return;
    }
    final CustomerContact? e = widget.existing;
    final DateTime now = DateTime.now();
    final String uid = e?.uid ?? ContactUid.generate();
    final int version = (e?.version ?? 0) + 1;
    final Map<String, dynamic> note = <String, dynamic>{
      ...?e?.note,
      'uid': uid,
      'type': _type,
      'remark': _remark.text.trim(),
    };
    final String phone3 = _phone3.text.trim();
    if (phone3.isEmpty) {
      note.remove('phone3');
    } else {
      note['phone3'] = phone3;
    }
    _putRecords(note, 'records', _records1);
    _putRecords(note, 'records2', _records2);
    _putRecords(note, 'records3', _records3);
    final String phone2 = _phone2.text.trim();
    final String name = _name.text.trim();
    final String tag = _tag.text.trim();
    final CustomerContact contact = CustomerContact(
      uid: uid,
      name: name.isEmpty ? phone : name,
      phone: phone,
      phone2: phone2.isEmpty ? null : phone2,
      tag: tag.isEmpty ? '客户' : tag,
      rating: e?.rating ?? 1,
      createdAt: e?.createdAt ?? now,
      note: note,
      version: version,
      updatedAt: now,
    );
    Navigator.of(context).pop(contact);
  }

  /// 把 note 里的记录还原成可编辑草稿。
  List<_RecordDraft> _draftsFrom(Object? raw) {
    final List<Map<String, dynamic>> items = ContactGridAdapter.recordItems(
      raw,
    );
    return <_RecordDraft>[
      for (final Map<String, dynamic> item in items)
        _RecordDraft(
          at:
              ContactGridAdapter.parseDate('${item['at'] ?? ''}') ??
              DateTime.now(),
          text: '${item['text'] ?? ''}',
        ),
    ];
  }

  /// 把草稿写回 note：空内容丢弃，全空时删除该键。
  static void _putRecords(
    Map<String, dynamic> note,
    String key,
    List<_RecordDraft> items,
  ) {
    final List<Map<String, dynamic>> json = <Map<String, dynamic>>[];
    for (final _RecordDraft item in items) {
      final String text = item.controller.text.trim();
      if (text.isEmpty) continue;
      json.add(<String, dynamic>{
        'at': item.at.toIso8601String(),
        'text': text,
      });
    }
    if (json.isEmpty) {
      note.remove(key);
    } else {
      note[key] = json;
    }
  }

  /// 一组跟进记录编辑器：逐条输入内容，可增删。
  Widget _buildRecordsField({
    required String label,
    required List<_RecordDraft> items,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
            const Spacer(),
            TextButton.icon(
              onPressed: () => setState(
                () => items.add(_RecordDraft(at: DateTime.now(), text: '')),
              ),
              icon: const Icon(Icons.add, size: 16),
              label: const Text('添加'),
            ),
          ],
        ),
        if (items.isEmpty)
          const Padding(
            padding: EdgeInsets.only(left: 4, bottom: 6),
            child: Text('暂无记录', style: TextStyle(color: Colors.grey)),
          ),
        for (int i = 0; i < items.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                SizedBox(
                  width: 92,
                  child: Text(
                    ContactGridAdapter.formatDate(items[i].at),
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ),
                Expanded(
                  child: TextField(
                    controller: items[i].controller,
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: '跟进内容',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '删除',
                  onPressed: () => setState(() {
                    final _RecordDraft removed = items.removeAt(i);
                    removed.controller.dispose();
                  }),
                  icon: const Icon(Icons.delete_outline, size: 18),
                ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? '新增客户' : '编辑客户'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TextField(
                controller: _name,
                autofocus: widget.existing == null,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: '姓名 / 楼盘房号'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _phone,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: '电话1（必填）'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _phone2,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: '电话2（可选）'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _phone3,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: '电话3（可选）'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _tag,
                decoration: const InputDecoration(labelText: '标签'),
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  const Text('客户类型：'),
                  const SizedBox(width: 12),
                  DropdownButton<String>(
                    value: _type,
                    items: _types
                        .map(
                          (String t) => DropdownMenuItem<String>(
                            value: t,
                            child: Text(t),
                          ),
                        )
                        .toList(),
                    onChanged: (String? value) {
                      if (value != null) setState(() => _type = value);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _remark,
                maxLines: 2,
                decoration: const InputDecoration(labelText: '备注'),
              ),
              const Divider(height: 20),
              _buildRecordsField(label: '电话1跟进记录', items: _records1),
              const SizedBox(height: 8),
              _buildRecordsField(label: '电话2跟进记录', items: _records2),
              const SizedBox(height: 8),
              _buildRecordsField(label: '电话3跟进记录', items: _records3),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Colors.red),
                  ),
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
        FilledButton(onPressed: _submit, child: const Text('保存')),
      ],
    );
  }
}

/// 跟进记录的编辑草稿（弹窗内用）。
class _RecordDraft {
  _RecordDraft({required this.at, required String text})
    : controller = TextEditingController(text: text);

  DateTime at;
  final TextEditingController controller;
}
