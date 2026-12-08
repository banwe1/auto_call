import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:auto_call/components/CustomerTile.dart';
import 'package:auto_call/components/CustomerTypeBadge.dart';
import 'package:auto_call/constants/AppConstants.dart';
import 'package:auto_call/services/NumberMeta.dart';
import 'package:auto_call/viewmodels/Customer.dart';

Customer _customer({String? note}) => Customer()
  ..id = 1
  ..name = '张三'
  ..phone = '13800138000'
  ..tag = '客户'
  ..createdAt = DateTime(2026, 12, 8, 9, 5, 7)
  ..rating = 1
  ..note = note;

Widget _wrap(Widget child) {
  return MaterialApp(
    theme: ThemeData(useMaterial3: true),
    home: Scaffold(body: child),
  );
}

void main() {
  test('客户类型配色：A 红 / B 橙 / C 蓝 / D 绿 / E 黑', () {
    expect(AppConstants.customerTypeColor('A'), AppColors.TYPE_A);
    expect(AppConstants.customerTypeColor('B'), AppColors.TYPE_B);
    expect(AppConstants.customerTypeColor('C'), AppColors.TYPE_C);
    expect(AppConstants.customerTypeColor('D'), AppColors.TYPE_D);
    expect(AppConstants.customerTypeColor('E'), AppColors.TYPE_E);
    expect(AppConstants.customerTypeColor('未知'), AppColors.TYPE_E);
  });

  testWidgets('卡片显示类型徽标、电话1/电话2、备注、上次通话、最后一条跟进', (WidgetTester tester) async {
    await tester.pumpWidget(
      _wrap(
        CustomerTile(
          customer: _customer(
            note: '{"type":"A","plot":"金地","backupPhone":"13900139000",'
                '"remark":"重点客户","dialedAt":"2026-12-08T11:00:00.000",'
                '"records":[{"at":"2026-12-08T10:30:00.000","text":"已加微信"}]}',
          ),
          onTap: () {},
        ),
      ),
    );

    expect(find.byType(CustomerTypeBadge), findsOneWidget);
    expect(find.text('A'), findsOneWidget);
    expect(find.text('联系人:金地张三'), findsOneWidget);
    expect(find.textContaining('金地'), findsOneWidget);
    expect(find.textContaining('13800138000'), findsOneWidget);
    expect(find.textContaining('13900139000'), findsOneWidget);
    expect(find.textContaining('重点客户'), findsOneWidget);
    expect(find.textContaining('0秒/2026/12/08 11:00:00'), findsOneWidget);
    expect(find.textContaining('已加微信'), findsOneWidget);
  });

  test('上次通话格式：时长 / 时间；未接通按 0 秒', () {
    final Customer customer = _customer(
      note: '{"dialedAt":"2026-12-08T11:00:00.000","connected":true,"dur":90}',
    );
    expect(
      CustomerTile.lastCallText(customer),
      '上次通话:1分30秒/2026/12/08 11:00:00',
    );
  });

  testWidgets('电话2 为空时不显示电话2', (WidgetTester tester) async {
    final Customer customer = _customer(note: '{"type":"E"}');
    await tester.pumpWidget(
      _wrap(CustomerTile(customer: customer, onTap: () {})),
    );
    expect(find.textContaining('电话2:'), findsNothing);
    expect(NumberMeta.backupPhoneOf(customer), isNull);
  });

  testWidgets('空字段不显示备注 / 上次通话 / 最后一条跟进', (WidgetTester tester) async {
    await tester.pumpWidget(
      _wrap(
        CustomerTile(customer: _customer(note: '{"type":"E"}'), onTap: () {}),
      ),
    );

    expect(find.textContaining('备注'), findsNothing);
    expect(find.textContaining('上次通话时间'), findsNothing);
    expect(find.textContaining('最后一条跟进记录'), findsNothing);
  });
}
