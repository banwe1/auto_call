import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trina_grid/trina_grid.dart';

/// trina_grid 兼容性冒烟测试：
/// 1) 在 material_ui 的 MaterialApp 下能否渲染；
/// 2) 修改单元格是否触发 onChanged。
void main() {
  testWidgets('TrinaGrid 渲染并触发 onChanged', (WidgetTester tester) async {
    TrinaGridOnChangedEvent? changed;
    late TrinaGridStateManager stateManager;

    final List<TrinaColumn> columns = <TrinaColumn>[
      TrinaColumn(
        title: '姓名',
        field: 'name',
        type: TrinaColumnType.text(),
        width: 160,
      ),
      TrinaColumn(
        title: '电话1',
        field: 'phone',
        type: TrinaColumnType.text(),
        width: 160,
      ),
    ];

    final List<TrinaRow> rows = <TrinaRow>[
      TrinaRow(
        cells: <String, TrinaCell>{
          'name': TrinaCell(value: '张三'),
          'phone': TrinaCell(value: '13800000000'),
        },
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TrinaGrid(
            columns: columns,
            rows: rows,
            onLoaded: (TrinaGridOnLoadedEvent event) {
              stateManager = event.stateManager;
            },
            onChanged: (TrinaGridOnChangedEvent event) {
              changed = event;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('姓名'), findsOneWidget);
    expect(find.text('张三'), findsOneWidget);

    stateManager.changeCellValue(
      rows.first.cells['name']!,
      '李四',
      force: true,
    );
    await tester.pumpAndSettle();

    expect(changed, isNotNull);
    expect(changed!.value, '李四');
    expect(changed!.oldValue, '张三');
    expect(find.text('李四'), findsOneWidget);
  });
}
