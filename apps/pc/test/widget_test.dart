import 'dart:convert';
import 'dart:io';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/main.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_storage.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_ui_state.dart';
import 'package:auto_call_pc/pc_hub/pc_xlsx_file_gateway.dart';
import 'package:auto_call_pc/pc_hub/table/contact_table.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 每个用例独立的 UI 状态文件，避免读写真实 Documents 目录。
Directory makeTempDir(String prefix) {
  final Directory dir = Directory.systemTemp.createTempSync(prefix);
  addTearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows 上句柄释放可能滞后；临时目录残留不影响断言结果。
    }
  });
  return dir;
}

Widget buildHome(
  PcHubServer server,
  Directory dir, {
  PcXlsxFileGateway? fileGateway,
}) {
  return MaterialApp(
    home: PcHubHomePage(
      server: server,
      autoStart: false,
      fileGateway: fileGateway,
      uiStateFile: File('${dir.path}/ui_state.json'),
    ),
  );
}

/// 不弹系统对话框的测试替身：记录是否被调用，并模拟用户取消（返回 null）。
class _FakeXlsxGateway implements PcXlsxFileGateway {
  bool openCalled = false;
  bool saveCalled = false;

  @override
  Future<String?> pickOpenXlsxPath() async {
    openCalled = true;
    return null;
  }

  @override
  Future<String?> pickSaveXlsxPath(String suggestedName) async {
    saveCalled = true;
    return null;
  }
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

    // 标题已移除：顶部改为左侧图标按钮 + 右侧当前页签。
    expect(find.textContaining('当前页签'), findsOneWidget);
    expect(find.text('新增'), findsWidgets);
    expect(find.textContaining('暂无客户'), findsOneWidget);

    // Hub 状态（配对码等）已移到设置页。
    await tester.tap(find.byIcon(Icons.settings));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Hub 设置'), findsOneWidget);
    expect(find.textContaining('配对码：'), findsOneWidget);
    expect(find.text('界面与字体'), findsOneWidget);

    // 返回主页，停止设置页的定时刷新。
    await tester.pageBack();
    await tester.pumpAndSettle();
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
        note: <String, dynamic>{
          'uid': 'u_edit_1',
          'type': 'A',
          'contactAt': '2026-12-01T10:00:00.000',
          'intervalDays': 2,
        },
        version: 1,
        updatedAt: at,
      ),
    ]);

    await tester.pumpWidget(buildHome(server, makeTempDir('pc_hub_home')));
    await tester.pumpAndSettle();

    // 双击只读列（下次联系）打开编辑弹窗；姓名已改为单击内联编辑。
    await tester.tap(find.text('2026-12-03'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('2026-12-03'));
    await tester.pumpAndSettle();
    expect(find.text('编辑客户'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, '电话1（必填）'), 'abc');
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pumpAndSettle();

    expect(find.textContaining('电话1只能含数字'), findsOneWidget);
    expect(find.text('编辑客户'), findsOneWidget);
  });

  testWidgets('查重合并保留最新一条并软删除其余', (WidgetTester tester) async {
    final PcHubServer server = PcHubServer(
      port: 0,
      storage: InMemoryPcHubStorage(),
    );
    addTearDown(server.stop);

    await server.upsertMany(<CustomerContact>[
      CustomerContact(
        uid: 'u_old',
        name: '13800000001',
        phone: '13800000001',
        tag: '客户',
        rating: 1,
        createdAt: DateTime(2026, 1, 1),
        note: <String, dynamic>{'uid': 'u_old', 'type': 'A'},
        version: 1,
        updatedAt: DateTime(2026, 1, 2),
      ),
      CustomerContact(
        uid: 'u_new',
        name: '张三',
        phone: '138-0000-0001',
        phone2: '13700000009',
        tag: 'VIP',
        rating: 1,
        createdAt: DateTime(2026, 1, 3),
        note: <String, dynamic>{
          'uid': 'u_new',
          'type': 'B',
          'remark': '老客户',
          'intervalDays': 30,
        },
        version: 2,
        updatedAt: DateTime(2026, 2, 1),
      ),
    ]);

    await tester.pumpWidget(buildHome(server, makeTempDir('pc_hub_home')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('查重合并'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 组重复电话'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, '合并'));
    await tester.pumpAndSettle();

    final List<CustomerContact> active = server.records
        .where((CustomerContact contact) => !contact.deleted)
        .toList(growable: false);
    expect(active.length, 1);
    expect(active.single.uid, 'u_new');
    expect(active.single.phone2, '13700000009');
    expect(active.single.tag, 'VIP');
    expect(active.single.note['remark'], '老客户');
    expect(active.single.version, 3);
    // records 只返回未删除项；recordCount 走 _store，仍保留 tombstone。
    expect(server.recordCount, 2);
  });

  testWidgets('回收站列出已删除客户并可恢复', (WidgetTester tester) async {
    final PcHubServer server = PcHubServer(
      port: 0,
      storage: InMemoryPcHubStorage(),
    );
    addTearDown(server.stop);

    await server.upsertMany(<CustomerContact>[
      CustomerContact(
        uid: 'u_trash',
        name: '王五',
        phone: '13900000005',
        tag: '客户',
        rating: 1,
        createdAt: DateTime(2026, 1, 1),
        note: <String, dynamic>{'uid': 'u_trash', 'type': 'A'},
        version: 1,
        updatedAt: DateTime(2026, 1, 2),
      ),
    ]);
    await server.delete('u_trash');
    expect(server.records, isEmpty);
    expect(server.deletedRecords.length, 1);

    await tester.pumpWidget(buildHome(server, makeTempDir('pc_hub_home')));
    await tester.pumpAndSettle();
    expect(find.textContaining('暂无客户'), findsOneWidget);

    await tester.tap(find.text('回收站'));
    await tester.pumpAndSettle();
    expect(find.text('回收站（1 条）'), findsOneWidget);
    expect(find.textContaining('王五'), findsOneWidget);
    expect(find.textContaining('删除于'), findsOneWidget);

    await tester.tap(find.text('恢复'));
    await tester.pumpAndSettle();

    expect(find.text('回收站是空的'), findsOneWidget);
    expect(server.records.length, 1);
    expect(server.records.single.uid, 'u_trash');
    // 删除已把版本提到 2，恢复再 +1，避免与旧墓碑版本撞车。
    expect(server.records.single.version, 3);
    expect(server.deletedRecords, isEmpty);

    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('王五'), findsOneWidget);
  });

  testWidgets('恢复同号记录先提示，取消则留在回收站', (WidgetTester tester) async {
    final PcHubServer server = PcHubServer(
      port: 0,
      storage: InMemoryPcHubStorage(),
    );
    addTearDown(server.stop);

    await server.upsertMany(<CustomerContact>[
      CustomerContact(
        uid: 'u_live',
        name: '张三',
        phone: '13800000001',
        tag: '客户',
        rating: 1,
        createdAt: DateTime(2026, 1, 1),
        note: <String, dynamic>{'uid': 'u_live', 'type': 'A'},
        version: 1,
        updatedAt: DateTime(2026, 1, 2),
      ),
      CustomerContact(
        uid: 'u_dup',
        name: '张三旧',
        phone: '138-0000-0001',
        tag: '客户',
        rating: 1,
        createdAt: DateTime(2026, 1, 1),
        note: <String, dynamic>{'uid': 'u_dup', 'type': 'A'},
        version: 1,
        updatedAt: DateTime(2026, 1, 3),
      ),
    ]);
    await server.delete('u_dup');
    expect(server.records.length, 1);

    await tester.pumpWidget(buildHome(server, makeTempDir('pc_hub_home')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('回收站'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复'));
    await tester.pumpAndSettle();

    expect(find.text('该号码已有活跃客户'), findsOneWidget);
    expect(find.textContaining('继续恢复会出现两条同号记录'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(server.deletedRecords.length, 1);
    expect(server.records.length, 1);
    expect(find.text('回收站（1 条）'), findsOneWidget);

    await tester.tap(find.text('恢复'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续恢复'));
    await tester.pumpAndSettle();

    expect(server.deletedRecords, isEmpty);
    expect(server.records.length, 2);
    expect(find.text('回收站是空的'), findsOneWidget);
  });

  testWidgets('查重合并可撤销：恢复被合并的两条记录', (WidgetTester tester) async {
    final PcHubServer server = PcHubServer(
      port: 0,
      storage: InMemoryPcHubStorage(),
    );
    addTearDown(server.stop);

    await server.upsertMany(<CustomerContact>[
      CustomerContact(
        uid: 'u_old',
        name: '13800000001',
        phone: '13800000001',
        tag: '客户',
        rating: 1,
        createdAt: DateTime(2026, 1, 1),
        note: <String, dynamic>{'uid': 'u_old', 'type': 'A'},
        version: 1,
        updatedAt: DateTime(2026, 1, 2),
      ),
      CustomerContact(
        uid: 'u_new',
        name: '张三',
        phone: '138-0000-0001',
        tag: 'VIP',
        rating: 1,
        createdAt: DateTime(2026, 1, 3),
        note: <String, dynamic>{'uid': 'u_new', 'type': 'B'},
        version: 2,
        updatedAt: DateTime(2026, 2, 1),
      ),
    ]);

    await tester.pumpWidget(buildHome(server, makeTempDir('pc_hub_home')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('查重合并'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '合并'));
    await tester.pumpAndSettle();
    expect(server.records.length, 1);
    expect(server.deletedRecords.length, 1);

    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();

    expect(server.deletedRecords, isEmpty);
    final List<CustomerContact> active = server.records;
    expect(active.length, 2);
    final CustomerContact revivedOld = active.firstWhere(
      (CustomerContact c) => c.uid == 'u_old',
    );
    // 合并后主记录版本 3，回退再 +1。
    final CustomerContact revivedNew = active.firstWhere(
      (CustomerContact c) => c.uid == 'u_new',
    );
    expect(revivedOld.version, 3);
    expect(revivedNew.version, 4);
    expect(revivedNew.note['type'], 'B');
  });

  testWidgets('回收站恢复可撤销：重新写回删除标记', (WidgetTester tester) async {
    final PcHubServer server = PcHubServer(
      port: 0,
      storage: InMemoryPcHubStorage(),
    );
    addTearDown(server.stop);

    await server.upsertMany(<CustomerContact>[
      CustomerContact(
        uid: 'u_trash',
        name: '王五',
        phone: '13900000005',
        tag: '客户',
        rating: 1,
        createdAt: DateTime(2026, 1, 1),
        note: <String, dynamic>{'uid': 'u_trash', 'type': 'A'},
        version: 1,
        updatedAt: DateTime(2026, 1, 2),
      ),
    ]);
    await server.delete('u_trash');

    await tester.pumpWidget(buildHome(server, makeTempDir('pc_hub_home')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('回收站'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(server.records.length, 1);

    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();

    expect(server.records, isEmpty);
    expect(server.deletedRecords.length, 1);
    // 1 -> 删除 2 -> 恢复 3 -> 撤销恢复 4。
    expect(server.deletedRecords.single.version, 4);
    expect(find.textContaining('暂无客户'), findsOneWidget);
  });

  testWidgets('删除选中可撤销：勾选后删除再撤销', (WidgetTester tester) async {
    final PcHubServer server = PcHubServer(
      port: 0,
      storage: InMemoryPcHubStorage(),
    );
    addTearDown(server.stop);

    await server.upsertMany(<CustomerContact>[
      CustomerContact(
        uid: 'u_del',
        name: '赵六',
        phone: '13700000006',
        tag: '客户',
        rating: 1,
        createdAt: DateTime(2026, 1, 1),
        note: <String, dynamic>{'uid': 'u_del', 'type': 'A'},
        version: 1,
        updatedAt: DateTime(2026, 1, 2),
      ),
    ]);

    await tester.pumpWidget(buildHome(server, makeTempDir('pc_hub_home')));
    await tester.pumpAndSettle();
    expect(find.text('赵六'), findsOneWidget);

    // 勾选状态通过表格控制器设置：勾选框的命中区域在测试里不稳定。
    final ContactTable table = tester.widget<ContactTable>(
      find.byType(ContactTable),
    );
    table.controller.setChecked('u_del', true);
    await tester.pumpAndSettle();

    await tester.tap(find.text('删除选中'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();

    expect(server.records, isEmpty);
    expect(server.deletedRecords.length, 1);

    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();

    expect(server.deletedRecords, isEmpty);
    expect(server.records.length, 1);
    // 1 -> 删除 2 -> 撤销恢复 3。
    expect(server.records.single.version, 3);
    expect(find.text('赵六'), findsOneWidget);
  });

  testWidgets('导出 Excel 通过文件对话框网关（取消则不写盘）', (WidgetTester tester) async {
    final Directory dir = makeTempDir('pc_hub_export');
    final PcHubServer server = PcHubServer(
      port: 0,
      storage: InMemoryPcHubStorage(),
    );
    addTearDown(server.stop);
    await server.upsertMany(<CustomerContact>[
      CustomerContact(
        uid: 'u_export',
        name: '张三',
        phone: '13800000001',
        tag: '客户',
        rating: 1,
        createdAt: DateTime(2026, 1, 1),
        note: <String, dynamic>{'uid': 'u_export', 'type': 'A'},
        version: 1,
        updatedAt: DateTime(2026, 1, 2),
      ),
    ]);
    final _FakeXlsxGateway gateway = _FakeXlsxGateway();

    await tester.pumpWidget(buildHome(server, dir, fileGateway: gateway));
    await tester.pumpAndSettle();

    await tester.tap(find.text('导出 Excel'));
    await tester.pumpAndSettle();

    expect(gateway.saveCalled, isTrue);
  });
  testWidgets('表头排序后行内编辑不触发重排', (WidgetTester tester) async {
    final PcHubServer server = PcHubServer(
      port: 0,
      storage: InMemoryPcHubStorage(),
    );
    addTearDown(server.stop);
    final DateTime at = DateTime(2026, 12, 10);
    // 插入顺序 B、A，用于验证“仅表头点击才排序”。
    await server.upsertMany(<CustomerContact>[
      CustomerContact(
        uid: 'u_order_b',
        name: 'B',
        phone: '13800000001',
        tag: '客户',
        rating: 1,
        createdAt: at,
        note: <String, dynamic>{'uid': 'u_order_b', 'type': 'A'},
        version: 1,
        updatedAt: at,
      ),
      CustomerContact(
        uid: 'u_order_a',
        name: 'A',
        phone: '13800000002',
        tag: '客户',
        rating: 1,
        createdAt: at,
        note: <String, dynamic>{'uid': 'u_order_a', 'type': 'A'},
        version: 1,
        updatedAt: at,
      ),
    ]);

    await tester.pumpWidget(buildHome(server, makeTempDir('pc_hub_order')));
    await tester.pumpAndSettle();

    List<String> rowNames() => tester
        .widget<ContactTable>(find.byType(ContactTable))
        .rows
        .map((CustomerContact c) => c.name)
        .toList();

    // 等价点击“姓名”表头：按姓名升序。
    tester.widget<ContactTable>(find.byType(ContactTable)).onSortRequested!(
      'name',
    );
    await tester.pumpAndSettle();
    expect(rowNames(), <String>['A', 'B']);

    // 行内把 B 改成 A0：若仍实时排序会跳到最前；期望保持原位置不变。
    await tester.tap(find.text('B'));
    // 姓名现位于可滚动区，与其他可编辑列一致：行内双击=整行编辑弹窗，
    // 单击内联编辑需等双击判定窗口（约 300ms）结束后才生效。
    await tester.pump(const Duration(milliseconds: 350));
    await tester.enterText(find.byType(TextField).first, 'A0');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    // 等待 300ms 防抖落库与重建。
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(rowNames(), <String>['A', 'A0']);
  });

  testWidgets('导入 Excel 通过文件对话框网关（取消则不落库）', (WidgetTester tester) async {
    final Directory dir = makeTempDir('pc_hub_import');
    final PcHubServer server = PcHubServer(
      port: 0,
      storage: InMemoryPcHubStorage(),
    );
    addTearDown(server.stop);
    final _FakeXlsxGateway gateway = _FakeXlsxGateway();

    await tester.pumpWidget(buildHome(server, dir, fileGateway: gateway));
    await tester.pumpAndSettle();

    await tester.tap(find.text('导入 Excel'));
    await tester.pumpAndSettle();

    expect(gateway.openCalled, isTrue);
    expect(server.records, isEmpty);
  });
  testWidgets('页签切换只显示当前标签，搜索默认隐藏可展开', (WidgetTester tester) async {
    final PcHubServer server = PcHubServer(
      port: 0,
      storage: InMemoryPcHubStorage(),
    );
    addTearDown(server.stop);
    final DateTime at = DateTime(2026, 12, 1);
    await server.upsertMany(<CustomerContact>[
      CustomerContact(
        uid: 'u_tab_a',
        name: '张三',
        phone: '13800000001',
        tag: '客户',
        rating: 1,
        createdAt: at,
        note: <String, dynamic>{'uid': 'u_tab_a', 'type': 'A'},
        version: 1,
        updatedAt: at,
      ),
      CustomerContact(
        uid: 'u_tab_b',
        name: '李四',
        phone: '13800000002',
        tag: 'VIP',
        rating: 1,
        createdAt: at,
        note: <String, dynamic>{'uid': 'u_tab_b', 'type': 'A'},
        version: 1,
        updatedAt: at,
      ),
    ]);

    await tester.pumpWidget(buildHome(server, makeTempDir('pc_hub_tabs')));
    await tester.pumpAndSettle();

    // 默认选中「客户」，VIP 联系人不应出现在表格里。
    expect(find.text('张三'), findsOneWidget);
    expect(find.text('李四'), findsNothing);
    expect(find.text('VIP'), findsOneWidget);

    await tester.tap(find.text('VIP'));
    await tester.pumpAndSettle();
    expect(find.text('李四'), findsOneWidget);
    expect(find.text('张三'), findsNothing);

    // 搜索框默认隐藏，点标题栏图标展开。
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.byIcon(Icons.search));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);

    await tester.enterText(find.byType(TextField), '李');
    await tester.pumpAndSettle();
    expect(find.text('李四'), findsOneWidget);
  });

  testWidgets('页签排序相互独立，只排当前标签页并各自记忆', (
    WidgetTester tester,
  ) async {
    final PcHubServer server = PcHubServer(
      port: 0,
      storage: InMemoryPcHubStorage(),
    );
    addTearDown(server.stop);
    final DateTime at = DateTime(2026, 12, 1);
    CustomerContact mk(String uid, String name, String tag, String phone,
            DateTime updated) =>
        CustomerContact(
          uid: uid,
          name: name,
          phone: phone,
          tag: tag,
          rating: 1,
          createdAt: at,
          note: <String, dynamic>{'uid': uid, 'type': 'A'},
          version: 1,
          updatedAt: updated,
        );
    // 默认顺序 = 下次联系升序（这里都无联系时间）→ 按更新时间倒序。
    // 客户页期望默认 [B, A]，VIP 页期望默认 [D, C]。
    await server.upsertMany(<CustomerContact>[
      mk('u_c_b', 'B', '客户', '13800000001', DateTime(2026, 1, 2)),
      mk('u_c_a', 'A', '客户', '13800000002', DateTime(2026, 1, 1)),
      mk('u_v_d', 'D', 'VIP', '13800000003', DateTime(2026, 1, 4)),
      mk('u_v_c', 'C', 'VIP', '13800000004', DateTime(2026, 1, 3)),
    ]);

    await tester.pumpWidget(
      buildHome(server, makeTempDir('pc_hub_tab_sort')),
    );
    await tester.pumpAndSettle();

    List<String> rowNames() => tester
        .widget<ContactTable>(find.byType(ContactTable))
        .rows
        .map((CustomerContact c) => c.name)
        .toList();

    // 客户页默认顺序。
    expect(rowNames(), <String>['B', 'A']);
    // 客户页按姓名升序 → [A, B]。
    tester.widget<ContactTable>(find.byType(ContactTable)).onSortRequested!(
      'name',
    );
    await tester.pumpAndSettle();
    expect(rowNames(), <String>['A', 'B']);

    // 切到 VIP：不受客户页排序影响，仍是自己的默认顺序 [D, C]。
    await tester.tap(find.text('VIP'));
    await tester.pumpAndSettle();
    expect(rowNames(), <String>['D', 'C']);
    // VIP 自己按姓名升序 → [C, D]。
    tester.widget<ContactTable>(find.byType(ContactTable)).onSortRequested!(
      'name',
    );
    await tester.pumpAndSettle();
    expect(rowNames(), <String>['C', 'D']);

    // 切回客户：保持客户页自己的排序 [A, B]（各页独立记忆）。
    await tester.tap(find.text('客户'));
    await tester.pumpAndSettle();
    expect(rowNames(), <String>['A', 'B']);
  });

  testWidgets('提醒筛选只看逾期', (WidgetTester tester) async {
    final PcHubServer server = PcHubServer(
      port: 0,
      storage: InMemoryPcHubStorage(),
    );
    addTearDown(server.stop);
    final DateTime now = DateTime.now();
    final DateTime base = DateTime(now.year, now.month, now.day);

    CustomerContact make(
      String uid,
      String name,
      DateTime contactAt,
      int intervalDays,
    ) {
      return CustomerContact(
        uid: uid,
        name: name,
        phone: '13800000000',
        tag: '客户',
        rating: 1,
        createdAt: base,
        note: <String, dynamic>{
          'uid': uid,
          'type': 'A',
          'contactAt': contactAt.toIso8601String(),
          'intervalDays': intervalDays,
        },
        version: 1,
        updatedAt: base,
      );
    }

    // 逾期：9 天前联系、间隔 1 天 → 下次联系为 8 天前。
    final CustomerContact overdue = make(
      'u_overdue',
      '逾期客户',
      base.subtract(const Duration(days: 9)),
      1,
    );
    // 未来：今天联系、间隔 7 天 → 下次联系为 7 天后。
    final CustomerContact future = make('u_future', '未来客户', base, 7);
    await server.upsertMany(<CustomerContact>[overdue, future]);

    await tester.pumpWidget(buildHome(server, makeTempDir('pc_hub_reminder')));
    await tester.pumpAndSettle();
    expect(find.text('逾期客户'), findsOneWidget);
    expect(find.text('未来客户'), findsOneWidget);

    await tester.tap(find.text('全部提醒'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('只看逾期').last);
    await tester.pumpAndSettle();

    expect(find.text('逾期客户'), findsOneWidget);
    expect(find.text('未来客户'), findsNothing);
  });

  testWidgets('启动恢复页码与表格滚动位置', (WidgetTester tester) async {
    final Directory dir = makeTempDir('pc_hub_restore_view');
    final PcHubServer server = PcHubServer(
      port: 0,
      storage: InMemoryPcHubStorage(),
    );
    addTearDown(server.stop);
    final DateTime at = DateTime(2026, 12, 1);
    await server.upsertMany(<CustomerContact>[
      for (int i = 0; i < 60; i++)
        CustomerContact(
          uid: 'u_restore_$i',
          name: '客户${i.toString().padLeft(2, '0')}',
          phone: '13800000000',
          tag: '客户',
          rating: 1,
          createdAt: at,
          note: <String, dynamic>{'uid': 'u_restore_$i', 'type': 'A'},
          version: 1,
          updatedAt: at,
        ),
    ]);
    const PcHubUiState state = PcHubUiState(
      activeTag: '客户',
      pageSize: 20,
      currentPage: 1,
      scrollOffset: 240,
      sortKeys: <String>['name:asc'],
    );
    File(
      '${dir.path}/ui_state.json',
    ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(state.toJson()));

    await tester.pumpWidget(buildHome(server, dir));
    // 界面状态文件是真实异步 IO：让出真实事件循环后再推进有限帧。
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    for (int i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    final ContactTable table = tester.widget<ContactTable>(
      find.byType(ContactTable),
    );
    expect(table.rows.length, 20);
    expect(table.rows.first.name, '客户20');

    final Scrollbar verticalBar = tester
        .widgetList<Scrollbar>(find.byType(Scrollbar))
        .firstWhere(
          (Scrollbar bar) =>
              bar.scrollbarOrientation == ScrollbarOrientation.right &&
              bar.thumbVisibility == true,
        );
    expect(verticalBar.controller!.offset, greaterThan(1));
  });
}
