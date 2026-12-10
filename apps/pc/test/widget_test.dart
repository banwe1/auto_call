import 'dart:io';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/main.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 每个用例独立的 UI 状态文件，避免读写真实 Documents 目录。
Directory makeTempDir(String prefix) {
  final Directory dir = Directory.systemTemp.createTempSync(prefix);
  addTearDown(() => dir.deleteSync(recursive: true));
  return dir;
}

Widget buildHome(PcHubServer server, Directory dir) {
  return MaterialApp(
    home: PcHubHomePage(
      server: server,
      autoStart: false,
      uiStateFile: File('${dir.path}/ui_state.json'),
    ),
  );
}

void main() {
  testWidgets('PC Hub 首页渲染状态与工具栏', (WidgetTester tester) async {
    final PcHubServer server = PcHubServer(
      port: 0,
      storage: InMemoryPcHubStorage(),
    );
    addTearDown(server.stop);

    await tester.pumpWidget(buildHome(server, makeTempDir('pc_hub_home')));
    await tester.pumpAndSettle();

    expect(find.text('Auto Call PC Hub'), findsOneWidget);
    expect(find.textContaining('配对码'), findsOneWidget);
    expect(find.text('新增'), findsWidgets);
    expect(find.textContaining('暂无客户'), findsOneWidget);
  });

  testWidgets('帮助按钮打开快捷键说明', (WidgetTester tester) async {
    final PcHubServer server = PcHubServer(
      port: 0,
      storage: InMemoryPcHubStorage(),
    );
    addTearDown(server.stop);

    await tester.pumpWidget(buildHome(server, makeTempDir('pc_hub_home')));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.help_outline));
    await tester.pumpAndSettle();

    expect(find.text('快捷键与操作说明'), findsOneWidget);
    expect(find.text('Ctrl + Z'), findsOneWidget);
    expect(find.textContaining('粘贴列顺序'), findsOneWidget);
  });

  testWidgets('编辑弹窗拒绝非法电话', (WidgetTester tester) async {
    final PcHubServer server = PcHubServer(
      port: 0,
      storage: InMemoryPcHubStorage(),
    );
    addTearDown(server.stop);
    final DateTime at = DateTime(2026, 12, 10);
    await server.upsertMany(<CustomerContact>[
      CustomerContact(
        uid: 'u_edit_1',
        name: '张三',
        phone: '13800000000',
        tag: '客户',
        rating: 1,
        createdAt: at,
        note: <String, dynamic>{'uid': 'u_edit_1', 'type': 'A'},
        version: 1,
        updatedAt: at,
      ),
    ]);

    await tester.pumpWidget(buildHome(server, makeTempDir('pc_hub_home')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('张三'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('张三'));
    await tester.pumpAndSettle();
    expect(find.text('编辑客户'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, '电话1（必填）'), 'abc');
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pumpAndSettle();

    expect(find.textContaining('电话1只能含数字'), findsOneWidget);
    expect(find.text('编辑客户'), findsOneWidget);
  });
}
