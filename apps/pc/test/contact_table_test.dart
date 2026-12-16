import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/table/contact_records_view_model.dart';
import 'package:auto_call_pc/pc_hub/table/contact_table.dart';
import 'package:auto_call_pc/pc_hub/table/contact_table_columns.dart';
import 'package:auto_call_pc/pc_hub/table/contact_table_controller.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

CustomerContact _contact({
  String uid = 'u1',
  String name = '张三',
  int intervalDays = 2,
  List<Map<String, dynamic>> records = const <Map<String, dynamic>>[],
}) {
  return CustomerContact(
    uid: uid,
    name: name,
    phone: '13800000000',
    phone2: '13900000000',
    tag: '客户',
    rating: 1,
    createdAt: DateTime(2026, 12, 1),
    note: <String, dynamic>{
      'uid': uid,
      'type': 'B',
      'remark': '重点客户',
      'contactAt': '2026-12-10T10:00:00.000',
      'intervalDays': intervalDays,
      'phone3': '13700000000',
      'records': records,
      'records2': <Map<String, dynamic>>[
        <String, dynamic>{'at': '2026-12-09T10:00:00.000', 'text': '电话2记录'},
      ],
    },
    version: 1,
    updatedAt: DateTime(2026, 12, 9),
  );
}

void main() {
  test('列顺序与标题符合 17 列布局', () {
    expect(
      kContactTableColumns.map((ContactTableColumn c) => c.key).toList(),
      <String>[
        'contactAt',
        'intervalDays',
        'nextAt',
        'reminder',
        'name',
        'phone',
        'records',
        'phone2',
        'records2',
        'phone3',
        'records3',
        'type',
        'extra1',
        'extra2',
        'extra3',
        'lastDialedAt',
        'dialCount',
        'updatedAt',
        'remark',
      ],
    );
    expect(kContactTableColumns.last.title, '备注');
    expect(kContactTableColumns[12].title, '其他信息①');
  });

  test('跟进记录单元格展示全量多行，不截断', () {
    final CustomerContact contact = _contact(
      records: <Map<String, dynamic>>[
        <String, dynamic>{'at': '2026-12-08T10:00:00.000', 'text': '第一条'},
        <String, dynamic>{'at': '2026-12-09T10:00:00.000', 'text': '第二条'},
      ],
    );
    final ContactTableColumn records = kContactTableColumns.firstWhere(
      (ContactTableColumn c) => c.key == 'records',
    );
    final String text = contactCellText(records, contact);
    expect(text.split('\n'), hasLength(2));
    expect(text, contains('第一条'));
    expect(text, contains('第二条'));
    expect(contactCellText(kContactTableColumns[11], contact), 'B');
    expect(contactCellText(kContactTableColumns.last, contact), '重点客户');
  });

  test('状态色只覆盖逾期/今天/明天，其他日期透明', () {
    final DateTime today = DateTime(2026, 12, 12);
    final CustomerContact overdue = _contact(intervalDays: 1);
    final CustomerContact dueToday = _contact(intervalDays: 2);
    final CustomerContact tomorrow = _contact(intervalDays: 3);
    final CustomerContact later = _contact(intervalDays: 10);

    expect(
      contactStatusBackground(overdue, today: today),
      const Color(0xFFFDECEA),
    );
    expect(
      contactStatusForeground(overdue, today: today),
      const Color(0xFFB42318),
    );
    expect(
      contactStatusBackground(dueToday, today: today),
      const Color(0xFFF4EBFF),
    );
    expect(
      contactStatusBackground(tomorrow, today: today),
      const Color(0xFFFFF7CC),
    );
    expect(contactStatusBackground(later, today: today), isNull);
  });

  test('行高按列宽测高，记录列截断到最大行数上限', () {
    expect(contactRowHeight(_contact()), greaterThanOrEqualTo(kMinRowHeight));
    final CustomerContact many = _contact(
      records: <Map<String, dynamic>>[
        for (int i = 0; i < 50; i++)
          <String, dynamic>{
            'at': '2026-12-09T10:00:00.000',
            'text': '第 $i 条比较长的跟进记录内容，用来触发多行换行与行高增长',
          },
      ],
    );
    final double tall = contactRowHeight(many);
    expect(tall, greaterThan(kMinRowHeight));
    final double cap =
        recordsViewportMaxHeight(12.5) + kCellVerticalPadding * 2;
    expect(tall, lessThanOrEqualTo(cap + 0.5));
    // 列宽越窄仍可能更高，但同样不能突破记录视口上限。
    final double narrow = contactRowHeight(
      many,
      widths: <String, double>{'records': 120},
    );
    expect(narrow, lessThanOrEqualTo(cap + 0.5));
  });
  test('字号增大时行高随之增大', () {
    final CustomerContact many = _contact(
      records: <Map<String, dynamic>>[
        for (int i = 0; i < 12; i++)
          <String, dynamic>{
            'at': '2026-12-09T10:00:00.000',
            'text': '第 $i 条比较长的跟进记录内容，用来触发多行换行与行高增长',
          },
      ],
    );
    final double small = contactRowHeight(
      many,
      widths: <String, double>{'records': 160},
      fontSize: 12.5,
    );
    final double large = contactRowHeight(
      many,
      widths: <String, double>{'records': 160},
      fontSize: 18,
    );
    expect(large, greaterThan(small));
  });

  testWidgets('列顺序与列宽覆盖生效', (WidgetTester tester) async {
    final ContactTableController controller = ContactTableController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 2400,
            height: 400,
            child: ContactTable(
              rows: <CustomerContact>[_contact()],
              controller: controller,
              onEditRequested: (CustomerContact _) {},
              columnOrder: const <String>[
                'name',
                'remark',
                'contactAt',
                'intervalDays',
                'nextAt',
                'reminder',
                'phone',
                'records',
                'phone2',
                'records2',
                'phone3',
                'records3',
                'type',
                'extra1',
                'extra2',
                'extra3',
                'lastDialedAt',
                'dialCount',
                'updatedAt',
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // 「备注」被排到可滚动列首位，应出现在「联系时间」左侧。
    final double remarkX = tester.getTopLeft(find.text('备注')).dx;
    final double contactAtX = tester.getTopLeft(find.text('联系时间')).dx;
    expect(remarkX, lessThan(contactAtX));
  });

  testWidgets('隐藏列后表头不显示且存在横向滚动条', (WidgetTester tester) async {
    final ContactTableController controller = ContactTableController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 1200,
            height: 400,
            child: ContactTable(
              rows: <CustomerContact>[_contact()],
              controller: controller,
              onEditRequested: (CustomerContact _) {},
              hiddenColumns: const <String>{'remark', 'records2'},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('备注'), findsNothing);
    expect(find.text('姓名'), findsOneWidget);
    expect(find.byType(Scrollbar), findsWidgets);
  });

  testWidgets('竖向滚动条只在视口最右侧且不随横向内容移动', (WidgetTester tester) async {
    final ContactTableController controller = ContactTableController();
    addTearDown(controller.dispose);
    final List<CustomerContact> rows = List<CustomerContact>.generate(
      30,
      (int i) => _contact(uid: 'u$i', name: '客户$i'),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            // 远窄于总列宽：必然横向溢出，用来验证滚动条不会被内容带到视口外。
            width: 700,
            height: 360,
            child: ContactTable(
              rows: rows,
              controller: controller,
              onEditRequested: (CustomerContact _) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final Finder verticalBars = find.byWidgetPredicate(
      (Widget w) =>
          w is Scrollbar &&
          w.scrollbarOrientation == ScrollbarOrientation.right &&
          w.thumbVisibility == true,
    );
    // 全表只保留一条可见的纵向滚动条（左侧固定列的自带滚动条已关闭）。
    expect(verticalBars, findsOneWidget);

    final Rect tableRect = tester.getRect(find.byType(ContactTable));
    final Rect barRect = tester.getRect(verticalBars);
    expect(barRect.right, moreOrLessEquals(tableRect.right, epsilon: 2));
    expect(barRect.bottom, lessThanOrEqualTo(tableRect.bottom));
  });

  testWidgets('鼠标左键可纵向与横向拖动表格', (WidgetTester tester) async {
    final ContactTableController controller = ContactTableController();
    addTearDown(controller.dispose);
    final List<CustomerContact> rows = List<CustomerContact>.generate(
      40,
      (int i) => _contact(uid: 'u$i', name: '客户$i'),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 700,
            height: 360,
            child: ContactTable(
              rows: rows,
              controller: controller,
              onEditRequested: (CustomerContact _) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final Scrollbar verticalBar = tester
        .widgetList<Scrollbar>(find.byType(Scrollbar))
        .firstWhere(
          (Scrollbar bar) =>
              bar.scrollbarOrientation == ScrollbarOrientation.right &&
              bar.thumbVisibility == true,
        );
    final Scrollbar horizontalBar = tester
        .widgetList<Scrollbar>(find.byType(Scrollbar))
        .firstWhere(
          (Scrollbar bar) =>
              bar.scrollbarOrientation == ScrollbarOrientation.bottom &&
              bar.thumbVisibility == true,
        );
    final ScrollController vertical = verticalBar.controller!;
    final ScrollController horizontal = horizontalBar.controller!;

    final TestGesture down = await tester.startGesture(
      tester.getCenter(find.byType(ContactTable)),
      kind: PointerDeviceKind.mouse,
    );
    for (int i = 0; i < 6; i++) {
      await down.moveBy(const Offset(0, -30));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await down.up();
    await tester.pumpAndSettle();
    expect(vertical.offset, greaterThan(0));

    final TestGesture right = await tester.startGesture(
      tester.getCenter(find.byType(ContactTable)),
      kind: PointerDeviceKind.mouse,
    );
    for (int i = 0; i < 6; i++) {
      await right.moveBy(const Offset(-30, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await right.up();
    await tester.pumpAndSettle();
    expect(horizontal.offset, greaterThan(0));
  });

  testWidgets('控制器维护勾选与业务撤销栈', (WidgetTester tester) async {
    final ContactTableController controller = ContactTableController();
    addTearDown(controller.dispose);
    final CustomerContact a = _contact(uid: 'a');
    final CustomerContact b = _contact(uid: 'b');

    controller.setChecked('a', true);
    controller.setChecked('b', true);
    expect(controller.checkedCount, 2);
    expect(
      controller
          .checkedContacts(<CustomerContact>[a, b])
          .map((CustomerContact contact) => contact.uid),
      <String>['a', 'b'],
    );

    bool reverted = false;
    controller.pushOperationUndo(
      label: '删除客户',
      revert: () async => reverted = true,
    );
    expect(controller.canUndo, isTrue);
    expect(controller.nextUndoLabel, '删除客户');
    expect(await controller.undoAsync(), isTrue);
    expect(reverted, isTrue);
    expect(controller.canUndo, isFalse);
    expect(await controller.undoAsync(), isFalse);
  });

  testWidgets('表格渲染、勾选、双击编辑、表头排序与筛选行', (WidgetTester tester) async {
    final ContactTableController controller = ContactTableController();
    addTearDown(controller.dispose);
    final CustomerContact contact = _contact();
    String? sortedKey;
    CustomerContact? edited;
    final Map<String, String> filters = <String, String>{};

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 1200,
            height: 400,
            child: ContactTable(
              rows: <CustomerContact>[contact],
              controller: controller,
              onEditRequested: (CustomerContact value) => edited = value,
              onSortRequested: (String key) => sortedKey = key,
              showFilterRow: true,
              filterValues: filters,
              onFilterChanged: (String key, String value) =>
                  filters[key] = value,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('张三'), findsOneWidget);
    expect(find.text('电话1跟进记录'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(19));

    await tester.tap(find.byKey(const ValueKey<String>('contact-check-u1')));
    await tester.pumpAndSettle();
    expect(controller.isChecked('u1'), isTrue);

    await tester.tap(find.text('姓名'));
    await tester.pumpAndSettle();
    expect(sortedKey, 'name');

    // 双击只读单元格（下次联系）触发整行编辑弹窗；姓名等可编辑列改为单击内联编辑。
    final String nextAtText = contactCellText(kContactTableColumns[2], contact);
    await tester.tap(find.text(nextAtText));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text(nextAtText));
    await tester.pumpAndSettle();
    expect(edited?.uid, 'u1');
  });
}
