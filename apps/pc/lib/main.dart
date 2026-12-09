import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_mdns.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_storage.dart';
import 'package:auto_call_pc/pc_hub/pc_xlsx_fixed_template.dart';
import 'package:auto_call_pc/pc_hub/pc_xlsx_parser.dart';
import 'package:material_ui/material_ui.dart';

void main() => runApp(const PcHubApp());

/// 应用根组件。
class PcHubApp extends StatelessWidget {
  const PcHubApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Auto Call PC Hub',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      home: const PcHubHomePage(),
    );
  }
}

/// PC Hub 主页：启动服务、展示配对信息、管理客户、导入导出固定模板。
class PcHubHomePage extends StatefulWidget {
  const PcHubHomePage({
    super.key,
    this.server,
    this.storeFile,
    this.exportFile,
    this.autoStart = true,
  });

  /// 可注入的服务实例（测试用）；为空时按默认路径创建。
  final PcHubServer? server;

  /// 持久化文件路径（默认 `Documents/auto_call/pc_hub_store.json`）。
  final File? storeFile;

  /// 固定模板导入导出路径（默认 `Documents/auto_call/客户固定模板.xlsx`）。
  final File? exportFile;

  /// 是否在 initState 中启动服务（测试可关闭）。
  final bool autoStart;

  @override
  State<PcHubHomePage> createState() => _PcHubHomePageState();
}

class _PcHubHomePageState extends State<PcHubHomePage> {
  late final PcHubServer _server;
  late final File _exportFile;

  bool _starting = true;
  String? _error;
  String _query = '';
  PcHubMdnsBroadcaster? _mdns;

  @override
  void initState() {
    super.initState();
    final String base = _defaultBaseDir();
    final File store =
        widget.storeFile ?? File(_join(base, 'pc_hub_store.json'));
    _exportFile = widget.exportFile ?? File(_join(base, '客户固定模板.xlsx'));
    _server = widget.server ?? PcHubServer(storage: FilePcHubStorage(store));
    if (widget.autoStart) {
      unawaited(_startServer());
    } else {
      _starting = false;
    }
  }

  @override
  void dispose() {
    final PcHubMdnsBroadcaster? mdns = _mdns;
    if (mdns != null) unawaited(mdns.stop());
    unawaited(_server.stop());
    super.dispose();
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

  List<CustomerContact> _filtered(List<CustomerContact> all) {
    final String query = _query.trim().toLowerCase();
    if (query.isEmpty) return all;
    return all
        .where((CustomerContact contact) {
          final String haystack =
              '${contact.name} ${contact.phone} ${contact.phone2 ?? ''} '
                      '${contact.tag} ${contact.note['type'] ?? ''} '
                      '${contact.note['remark'] ?? ''}'
                  .toLowerCase();
          return haystack.contains(query);
        })
        .toList(growable: false);
  }

  String _statusText() {
    if (_error != null) return '启动失败';
    if (_starting) return '启动中…';
    return _server.running ? '运行中' : '未运行';
  }

  Color _statusColor() {
    if (_error != null) return Colors.red;
    if (_starting) return Colors.orange;
    return _server.running ? Colors.green : Colors.grey;
  }

  String _mdnsStatusText() {
    final PcHubMdnsBroadcaster? mdns = _mdns;
    if (mdns == null) return '未广播';
    return mdns.running ? '已广播 ${SyncProtocol.serviceType}' : '广播失败';
  }

  String _maskToken(String token) {
    if (token.length <= 8) return '••••';
    return '${token.substring(0, 4)}…${token.substring(token.length - 4)}';
  }

  String _formatTime(DateTime value) {
    final DateTime local = value.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openEditor({CustomerContact? existing}) async {
    final CustomerContact? result = await showDialog<CustomerContact>(
      context: context,
      builder: (BuildContext ctx) => _ContactEditorDialog(existing: existing),
    );
    if (result == null) return;
    await _server.upsert(result);
    if (mounted) setState(() {});
  }

  Future<void> _confirmDelete(CustomerContact contact) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('删除客户'),
        content: Text('确认删除“${contact.name}”？会写入删除标记并参与同步。'),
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
    await _server.delete(contact.uid);
    if (mounted) setState(() {});
  }

  Future<void> _importTemplate() async {
    try {
      if (!await _exportFile.exists()) {
        _toast('未找到固定模板：${_exportFile.path}\n请先“导出模板”，或用 Excel 放到该路径后再导入。');
        return;
      }
      final Uint8List bytes = await _exportFile.readAsBytes();
      final List<CustomerContact> contacts = PcXlsxParser.parse(bytes);
      if (contacts.isEmpty) {
        _toast('未从模板解析到联系人');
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

  Future<void> _exportTemplate() async {
    try {
      final List<CustomerContact> records = _server.records;
      final Uint8List bytes = PcXlsxFixedTemplate.build(
        contacts: records,
        now: DateTime.now(),
      );
      await _exportFile.parent.create(recursive: true);
      await _exportFile.writeAsBytes(bytes);
      _toast('已导出 ${records.length} 条到：${_exportFile.path}');
    } catch (error) {
      _toast('导出失败：$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<CustomerContact> records = _filtered(_server.records);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Auto Call PC Hub'),
        actions: <Widget>[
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
            _buildStatusCard(context),
            const SizedBox(height: 12),
            _buildToolbar(context),
            const SizedBox(height: 12),
            Expanded(child: _buildList(context, records)),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusCard(BuildContext context) {
    final String? persistError = _server.persistenceError;
    return Card(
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
                  '端口：${_server.running ? _server.port : SyncProtocol.defaultPort}',
                ),
                Text('记录：${_server.recordCount} 条'),
                Text('协议：v${SyncProtocol.version}'),
                Text('mDNS：${_mdnsStatusText()}'),
              ],
            ),
            const SizedBox(height: 12),
            SelectableText(
              '配对码：${_server.pairingCode}',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 4),
            SelectableText('设备 Token（配对后下发）：${_maskToken(_server.token)}'),
            if (_mdns?.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'mDNS 错误：${_mdns!.error}',
                  style: const TextStyle(color: Colors.orange),
                ),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '错误：$_error',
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
              onPressed: _starting ? null : () => _openEditor(),
              icon: const Icon(Icons.add),
              label: const Text('新增'),
            ),
            OutlinedButton.icon(
              onPressed: _importTemplate,
              icon: const Icon(Icons.file_upload_outlined),
              label: const Text('导入模板'),
            ),
            OutlinedButton.icon(
              onPressed: _exportTemplate,
              icon: const Icon(Icons.file_download_outlined),
              label: const Text('导出模板'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildList(BuildContext context, List<CustomerContact> records) {
    if (_starting) {
      return const Center(child: CircularProgressIndicator());
    }
    if (records.isEmpty) {
      return Center(
        child: Text(
          _query.isEmpty ? '暂无客户，点“新增”或“导入模板”开始' : '没有匹配“$_query”的客户',
        ),
      );
    }
    return ListView.separated(
      itemCount: records.length,
      separatorBuilder: (BuildContext _, int _) => const Divider(height: 1),
      itemBuilder: (BuildContext context, int index) =>
          _buildTile(context, records[index]),
    );
  }

  Widget _buildTile(BuildContext context, CustomerContact contact) {
    final String type = '${contact.note['type'] ?? ''}';
    final String remark = '${contact.note['remark'] ?? ''}';
    final List<String> parts = <String>[
      '电话1 ${contact.phone}',
      if (contact.phone2 != null && contact.phone2!.isNotEmpty)
        '电话2 ${contact.phone2}',
      if (type.isNotEmpty) '类型 $type',
      if (contact.tag.isNotEmpty) '标签 ${contact.tag}',
      if (remark.isNotEmpty) '备注 $remark',
      '更新 ${_formatTime(contact.updatedAt)}',
    ];
    return ListTile(
      title: Text(contact.name.isEmpty ? contact.phone : contact.name),
      subtitle: Text(parts.join('  ·  ')),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          IconButton(
            tooltip: '编辑',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => _openEditor(existing: contact),
          ),
          IconButton(
            tooltip: '删除',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _confirmDelete(contact),
          ),
        ],
      ),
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

  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _phone2;
  late final TextEditingController _tag;
  late final TextEditingController _remark;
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
    super.dispose();
  }

  void _submit() {
    final String phone = _phone.text.trim();
    if (phone.isEmpty) {
      setState(() => _error = '电话1不能为空');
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

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? '新增客户' : '编辑客户'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TextField(
                controller: _name,
                decoration: const InputDecoration(labelText: '姓名 / 楼盘房号'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _phone,
                decoration: const InputDecoration(labelText: '电话1（必填）'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _phone2,
                decoration: const InputDecoration(labelText: '电话2（可选）'),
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
