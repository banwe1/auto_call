import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/contact_grid.dart';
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
    final int before =
        tester.widget<TrinaGrid>(find.byType(TrinaGrid)).rows.length;

    key.currentState!.addDraftRow();
    await tester.pumpAndSettle();

    final int after =
        tester.widget<TrinaGrid>(find.byType(TrinaGrid)).rows.length;
    expect(after, before + 1);
  });
}
