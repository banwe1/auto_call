import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/contact_grid.dart';
import 'package:auto_call_pc/pc_hub/contact_grid_adapter.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_ui_state.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trina_grid/trina_grid.dart';

void main() {
  testWidgets('ContactGrid 渲染已有行并支持新增草稿', (WidgetTester tester) async {
    final DateTime at = DateTime(2026, 12, 10);
    final CustomerContact contact = CustomerContact(
      uid: 'u1',
      name: '张三',
      phone: '13800000000',
      tag: '客户',
      rating: 1,
      createdAt: at,
      note: <String, dynamic>{'uid': 'u1', 'type': 'A', 'intervalDays': 0},
      version: 1,
      updatedAt: at,
    );
    final GlobalKey<ContactGridState> key = GlobalKey<ContactGridState>();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 1000,
            height: 600,
            child: ContactGrid(
              key: key,
              contacts: <CustomerContact>[contact],
              onContactChanged: (CustomerContact _) {},
              onEditRequested: (CustomerContact _) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('张三'), findsOneWidget);
    final int before = tester
        .widget<TrinaGrid>(find.byType(TrinaGrid))
        .rows
        .length;

    key.currentState!.addDraftRow();
    await tester.pumpAndSettle();

    final int after = tester
        .widget<TrinaGrid>(find.byType(TrinaGrid))
        .rows
        .length;
    expect(after, before + 1);
  });

  testWidgets('addDraftRow 真正插入网格行（stateManager 行数 +1）', (
    WidgetTester tester,
  ) async {
    final GlobalKey<ContactGridState> key = GlobalKey<ContactGridState>();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 1000,
            height: 600,
            child: ContactGrid(
              key: key,
              contacts: <CustomerContact>[_sampleContact()],
              onContactChanged: (CustomerContact _) {},
              onEditRequested: (CustomerContact _) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    TrinaGridState grid = tester.state<TrinaGridState>(find.byType(TrinaGrid));
    expect(grid.stateManager.rows.length, 1);

    key.currentState!.addDraftRow();
    await tester.pumpAndSettle();

    grid = tester.state<TrinaGridState>(find.byType(TrinaGrid));
    expect(grid.stateManager.rows.length, 2);
  });

  testWidgets('筛选行可开关，清除筛选不抛异常', (WidgetTester tester) async {
    final GlobalKey<ContactGridState> key = GlobalKey<ContactGridState>();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 1000,
            height: 600,
            child: ContactGrid(
              key: key,
              contacts: <CustomerContact>[_sampleContact()],
              onContactChanged: (CustomerContact _) {},
              onEditRequested: (CustomerContact _) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final TrinaGridState grid = tester.state<TrinaGridState>(
      find.byType(TrinaGrid),
    );
    expect(grid.stateManager.showColumnFilter, isFalse);

    key.currentState!.setShowColumnFilter(true);
    await tester.pumpAndSettle();
    expect(grid.stateManager.showColumnFilter, isTrue);

    key.currentState!.clearColumnFilters();
    key.currentState!.setShowColumnFilter(false);
    await tester.pumpAndSettle();
    expect(grid.stateManager.showColumnFilter, isFalse);
  });
  testWidgets('编辑单元格后可撤销回原值', (WidgetTester tester) async {
    final List<CustomerContact> changed = <CustomerContact>[];
    final GlobalKey<ContactGridState> key = GlobalKey<ContactGridState>();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 1000,
            height: 600,
            child: ContactGrid(
              key: key,
              contacts: <CustomerContact>[_sampleContact()],
              onContactChanged: (CustomerContact contact) {
                changed.add(contact);
              },
              onEditRequested: (CustomerContact _) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final TrinaGridState grid = tester.state<TrinaGridState>(
      find.byType(TrinaGrid),
    );
    final TrinaRow row = grid.stateManager.rows.first;
    grid.stateManager.changeCellValue(
      row.cells[ContactGridFields.name]!,
      '李四',
      force: true,
    );
    await tester.pumpAndSettle();

    expect(changed.last.name, '李四');
    expect(key.currentState!.canUndo, isTrue);

    final bool undone = key.currentState!.undo();
    await tester.pumpAndSettle();

    expect(undone, isTrue);
    expect(row.cells[ContactGridFields.name]!.value, '张三');
    expect(changed.last.name, '张三');
    expect(key.currentState!.canUndo, isFalse);
    expect(key.currentState!.undo(), isFalse);
  });

  testWidgets('Ctrl+Z 键盘触发撤销', (WidgetTester tester) async {
    final GlobalKey<ContactGridState> key = GlobalKey<ContactGridState>();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 1000,
            height: 600,
            child: ContactGrid(
              key: key,
              contacts: <CustomerContact>[_sampleContact()],
              onContactChanged: (CustomerContact _) {},
              onEditRequested: (CustomerContact _) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final TrinaGridState grid = tester.state<TrinaGridState>(
      find.byType(TrinaGrid),
    );
    final TrinaRow row = grid.stateManager.rows.first;
    grid.stateManager.changeCellValue(
      row.cells[ContactGridFields.name]!,
      '李四',
      force: true,
    );
    await tester.pumpAndSettle();
    expect(key.currentState!.canUndo, isTrue);

    // 全局键盘监听不依赖焦点链，直接模拟 Ctrl+Z。
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(row.cells[ContactGridFields.name]!.value, '张三');
    expect(key.currentState!.canUndo, isFalse);
  });

  testWidgets('启动时套用列宽、排序与筛选行，并在变化时回调', (WidgetTester tester) async {
    final List<PcHubUiState> emitted = <PcHubUiState>[];
    final GlobalKey<ContactGridState> key = GlobalKey<ContactGridState>();
    const PcHubUiState initial = PcHubUiState(
      columnWidths: <String, double>{'name': 220},
      sortKeys: <String>['name:desc'],
      showFilterRow: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 1000,
            height: 600,
            child: ContactGrid(
              key: key,
              contacts: <CustomerContact>[_sampleContact()],
              initialViewState: initial,
              onViewStateChanged: emitted.add,
              onContactChanged: (CustomerContact _) {},
              onEditRequested: (CustomerContact _) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final TrinaGridState grid = tester.state<TrinaGridState>(
      find.byType(TrinaGrid),
    );
    expect(grid.stateManager.showColumnFilter, isTrue);

    final TrinaColumn name = grid.stateManager.columns.firstWhere(
      (TrinaColumn column) => column.field == ContactGridFields.name,
    );
    expect(name.width, 220);
    expect(name.sort, TrinaColumnSort.descending);

    final PcHubUiState current = key.currentState!.currentViewState();
    expect(current.showFilterRow, isTrue);
    expect(current.sortKeys, contains('name:desc'));
    expect(current.columnWidths[ContactGridFields.name], 220);

    // 点列标题切换排序，应把最新状态回传主页持久化。
    await tester.tap(find.text('姓名').first);
    await tester.pumpAndSettle();
    expect(emitted, isNotEmpty);
    expect(emitted.last.sortKeys, isNot(contains('name:desc')));
  });
}

CustomerContact _sampleContact() {
  final DateTime at = DateTime(2026, 12, 10);
  return CustomerContact(
    uid: 'u1',
    name: '张三',
    phone: '13800000000',
    tag: '客户',
    rating: 1,
    createdAt: at,
    note: <String, dynamic>{'uid': 'u1', 'type': 'A', 'intervalDays': 0},
    version: 1,
    updatedAt: at,
  );
}
