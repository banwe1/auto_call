import 'dart:io';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/pc_xlsx_fixed_template.dart';
import 'package:material_ui/material_ui.dart';

void main() => runApp(const PcHubApp());

class PcHubApp extends StatelessWidget {
  const PcHubApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Auto Call PC Hub',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
      ),
      home: const PcHubHomePage(),
    );
  }
}

class PcHubHomePage extends StatelessWidget {
  const PcHubHomePage({super.key});

  CustomerMergeResult _sampleMerge() {
    final DateTime at = DateTime.utc(2026, 12, 9, 10);
    final CustomerContact local = CustomerContact(
      uid: 'demo-local',
      name: '本地草稿',
      phone: '13800138000',
      tag: '客户',
      rating: 1,
      createdAt: DateTime.utc(2026, 12, 1, 9),
      note: const <String, dynamic>{'uid': 'demo-local', 'version': 1},
      version: 1,
      updatedAt: at,
    );
    final CustomerContact remote = CustomerContact(
      uid: 'demo-local',
      name: 'PC Hub 联系人',
      phone: '13800138000',
      tag: '客户',
      rating: 1,
      createdAt: DateTime.utc(2026, 12, 1, 9),
      note: const <String, dynamic>{'uid': 'demo-local', 'version': 2},
      version: 2,
      updatedAt: at.add(const Duration(hours: 1)),
    );
    return CustomerSyncEngine.merge(
      local: <CustomerContact>[local],
      remote: <CustomerContact>[remote],
    );
  }

  Future<void> _exportSample(BuildContext context) async {
    final String home =
        Platform.environment['USERPROFILE'] ??
        Platform.environment['HOME'] ??
        Directory.current.path;
    final File file = File(
      <String>[
        home,
        'Documents',
        'auto_call',
        '客户固定模板.xlsx',
      ].join(Platform.pathSeparator),
    );
    try {
      await file.parent.create(recursive: true);
      await file.writeAsBytes(
        PcXlsxFixedTemplate.build(
          contacts: <CustomerContact>[_demoContact()],
          now: DateTime.now(),
        ),
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('已导出：${file.path}')));
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('导出失败')));
    }
  }

  CustomerContact _demoContact() {
    final DateTime now = DateTime.now();
    return CustomerContact(
      uid: 'demo-u1',
      name: '金地801张三88',
      phone: '13800138000',
      phone2: '13900139000',
      tag: '微信',
      rating: 1,
      createdAt: now.subtract(const Duration(days: 1)),
      note: <String, dynamic>{
        'uid': 'demo-u1',
        'contactAt': now.toIso8601String(),
        'intervalDays': 30,
        'type': 'B',
        'remark': '重点客户',
        'records': <Map<String, dynamic>>[
          <String, dynamic>{'at': now.toIso8601String(), 'text': '电话1记录'},
        ],
      },
      version: 1,
      updatedAt: now,
    );
  }

  @override
  Widget build(BuildContext context) {
    final CustomerMergeResult result = _sampleMerge();
    final String mergedName = result.toSave.isEmpty
        ? '无'
        : result.toSave.first.name;
    return Scaffold(
      appBar: AppBar(title: const Text('Auto Call PC Hub')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '共享契约已接通',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(
                  '协议 v${SyncProtocol.version} · 端口 ${SyncProtocol.defaultPort} · '
                  'mDNS ${SyncProtocol.serviceType}',
                ),
                const SizedBox(height: 24),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.sync),
                    title: const Text('同步合并示例'),
                    subtitle: Text(
                      '远端更新 ${result.remoteNewer} 条，'
                      '本地推送 ${result.localNewer} 条；结果：$mergedName',
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => _exportSample(context),
                  icon: const Icon(Icons.file_download_outlined),
                  label: const Text('导出固定模板示例'),
                ),
                const SizedBox(height: 8),
                const Text(
                  '已接入：HTTP / WebSocket / token / OOXML 固定模板；mDNS 待做。',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
