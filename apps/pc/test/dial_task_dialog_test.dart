import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/dial/send_dial_task_dialog.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

CustomerContact _c(String uid, {String? phone, String? phone2}) {
  return CustomerContact(
    uid: uid,
    name: '客户$uid',
    phone: phone ?? '13800000000',
    phone2: phone2,
    tag: '客户',
    rating: 1,
    createdAt: DateTime(2026, 12, 1),
    note: const <String, dynamic>{'intervalDays': 2},
    version: 1,
    updatedAt: DateTime(2026, 12, 2),
  );
}

Future<void> _pumpDialog(
  WidgetTester tester, {
  required List<CustomerContact> contacts,
  required bool smartMode,
  int target = 3,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: SendDialTaskDialog(
        devices: const <PcDeviceSession>[],
        deviceLabels: const <String, String>{},
        sourceContacts: contacts,
        smartMode: smartMode,
        initialBatchName: 'PC-20261214-1030',
        initialTargetCount: target,
        initialAutoStart: true,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('智能模式只显示前 N 行，删除后用备用补位', (WidgetTester tester) async {
    final List<CustomerContact> contacts = <CustomerContact>[
      for (int i = 0; i < 6; i++)
        _c('u$i', phone: '138000${i.toString().padLeft(5, '0')}'),
    ];
    await _pumpDialog(tester, contacts: contacts, smartMode: true, target: 3);

    expect(
      find.byKey(const ValueKey<String>('dial-target-input')),
      findsOneWidget,
    );
    expect(find.textContaining('备用 3 条'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('dial-preview-row-2')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('dial-preview-row-3')),
      findsNothing,
    );
    expect(find.text('13800000000'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey<String>('dial-preview-delete-0')),
    );
    await tester.pumpAndSettle();

    // 第 1 行被删，备用里的第 4 个号码（u3）补位。
    expect(find.text('13800000000'), findsNothing);
    expect(find.text('13800000003'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('dial-preview-row-2')),
      findsOneWidget,
    );
  });

  testWidgets('手动模式隐藏取号数量，展示所选客户的全部号码', (WidgetTester tester) async {
    final List<CustomerContact> contacts = <CustomerContact>[
      _c('a', phone: '1111111', phone2: '2222222'),
      _c('b', phone: '3333333'),
    ];
    await _pumpDialog(tester, contacts: contacts, smartMode: false);

    expect(find.textContaining('手动选号'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('dial-target-input')),
      findsNothing,
    );
    expect(find.text('1111111'), findsOneWidget);
    expect(find.text('2222222'), findsOneWidget);
    expect(find.text('3333333'), findsOneWidget);
  });
}
