import 'package:flutter_test/flutter_test.dart';

import 'package:auto_call/constants/AppConstants.dart';
import 'package:auto_call/services/NumberMeta.dart';
import 'package:auto_call/viewmodels/Customer.dart';

Customer _customer({String tag = '客户', String? note}) => Customer()
  ..id = 1
  ..name = '张三'
  ..phone = '13800138000'
  ..tag = tag
  ..createdAt = DateTime(2026, 12, 8, 10)
  ..rating = 1
  ..note = note;

void main() {
  test('旧跟进状态归一为默认标签「客户」，正常标签保持不变', () {
    expect(NumberMeta.labelOf(_customer(tag: '初访')), '客户');
    expect(NumberMeta.labelOf(_customer(tag: '已成交')), '客户');
    expect(NumberMeta.labelOf(_customer(tag: '到店')), '到店');
  });

  test('旧多标签数组回退取第一个', () {
    final Customer customer = _customer(tag: '', note: '{"tags":["微信","外地"]}');
    expect(NumberMeta.labelOf(customer), '微信');
  });

  test('下次联络 = 联络时间 + 间隔天数', () {
    final Customer customer = _customer(
      note: '{"contactAt":"2026-12-08T10:00:00.000","intervalDays":30}',
    );
    expect(
      NumberMeta.nextContactOf(customer),
      DateTime(2026, 12, 8, 10).add(const Duration(days: 30)),
    );
  });

  test('跟进记录按时间升序、最新为 last，可删除', () {
    final Customer customer = _customer();
    NumberMeta.addRecord(customer, '第一条', at: DateTime(2026, 1, 1, 9));
    NumberMeta.addRecord(customer, '第二条', at: DateTime(2026, 1, 2, 9));

    final List<FollowRecord> records = NumberMeta.recordsOf(customer);
    expect(records.length, 2);
    expect(records.first.text, '第一条');
    expect(NumberMeta.lastRecordOf(customer)!.text, '第二条');

    expect(NumberMeta.removeRecord(customer, records.first), isTrue);
    expect(NumberMeta.recordsOf(customer).length, 1);
  });

  test('客户类型归一到 A~E', () {
    expect(AppConstants.normalizeCustomerType('a类'), 'A');
    expect(AppConstants.normalizeCustomerType('B级'), 'B');
    expect(AppConstants.normalizeCustomerType(''), 'E');
    expect(AppConstants.normalizeCustomerType('Z'), 'E');
  });
}
