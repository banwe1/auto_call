import 'package:auto_call_pc/pc_hub/table/contact_records_cell.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('点按记录区就地追加：输入后点保存回调 onAppend', (WidgetTester tester) async {
    String? appended;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 260,
              height: 160,
              child: RecordsCell(
                groupKey: 'records',
                items: const <Map<String, dynamic>>[],
                width: 260,
                onAppend: (String text) => appended = text,
                onDelete: (int index) {},
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('点击添加记录'), findsOneWidget);
    await tester.tap(find.text('点击添加记录'));
    await tester.pumpAndSettle();

    final Finder field = find.byType(TextField);
    expect(field, findsOneWidget);
    await tester.enterText(field, '第一次沟通');
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pumpAndSettle();

    expect(appended, '第一次沟通');
  });

  testWidgets('已有记录逐条展示且底部有添加入口', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 260,
              height: 200,
              child: RecordsCell(
                groupKey: 'records',
                items: const <Map<String, dynamic>>[
                  <String, dynamic>{'at': '2026-08-15', 'text': 'w'},
                  <String, dynamic>{'at': '2026-10-10', 'text': '考虑'},
                ],
                width: 260,
                onAppend: (_) {},
                onDelete: (_) {},
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.textContaining('2026-08-15'), findsOneWidget);
    expect(find.textContaining('2026-10-10'), findsOneWidget);
    expect(find.text('添加记录'), findsOneWidget);
  });
}
