import 'package:auto_call_pc/pc_hub/table/contact_records_cell.dart';
import 'package:flutter/gestures.dart';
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

  testWidgets('悬停时鼠标滚轮可向上翻阅溢出记录', (WidgetTester tester) async {
    final List<Map<String, dynamic>> items = <Map<String, dynamic>>[
      for (int i = 0; i < 40; i++)
        <String, dynamic>{
          'at': '2026-11-01T08:00:00.000',
          'text': '第 $i 条跟进记录，用来制造可见区域溢出的长文本内容',
        },
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 260,
              height: 240,
              child: RecordsCell(
                groupKey: 'records',
                items: items,
                width: 260,
                onAppend: (_) {},
                onDelete: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 悬停到记录区，触发 _hovered 与溢出测量。
    final TestGesture mouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    await mouse.addPointer(location: Offset.zero);
    await tester.pump();
    await mouse.moveTo(tester.getCenter(find.byType(RecordsCell)));
    await tester.pumpAndSettle();

    final ScrollableState scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    // 默认锚底：像素应位于底部且可继续向上翻。
    final double before = scrollable.position.pixels;
    expect(before, greaterThan(0));

    final Offset center = tester.getCenter(find.byType(RecordsCell));
    final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(center));
    await tester.pump();
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, -120)));
    await tester.pumpAndSettle();

    // 向上滚动后偏移量应减少（内容往下走，看到更早的历史）。
    expect(scrollable.position.pixels, lessThan(before));
  });
}
