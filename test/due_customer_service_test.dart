import 'package:flutter_test/flutter_test.dart';

import 'package:auto_call/services/DueCustomerService.dart';
import 'package:auto_call/viewmodels/Customer.dart';

Customer _customer({
  required int id,
  String name = '张三',
  String? contactAt,
  int interval = 0,
  String? extra,
}) =>
    Customer()
      ..id = id
      ..name = name
      ..phone = '13800138${id.toString().padLeft(3, '0')}'
      ..tag = '客户'
      ..createdAt = DateTime(2026, 12, 1, 9)
      ..rating = 1
      ..note = '{"contactAt":"$contactAt","intervalDays":$interval'
          '${extra == null ? '' : ',$extra'}}';

void main() {
  final DateTime now = DateTime(2026, 12, 9, 10);

  test('待联系筛选边界：逾期待办、今日、未来7天、未来30天', () {
    final List<Customer> customers = <Customer>[
      _customer(id: 1, contactAt: '2026-12-01T09:00:00.000'),
      _customer(id: 2, contactAt: '2026-12-09T08:00:00.000'),
      _customer(id: 3, contactAt: '2026-12-10T08:00:00.000'),
      _customer(id: 4, contactAt: '2026-12-19T08:00:00.000'),
      _customer(id: 5, contactAt: '2027-01-30T08:00:00.000'),
    ];

    expect(
      DueCustomerService.filter(customers, filter: DueFilter.overdue, now: now)
          .map((Customer e) => e.id),
      <int>[1],
    );
    expect(
      DueCustomerService.filter(customers, filter: DueFilter.today, now: now)
          .map((Customer e) => e.id),
      <int>[2],
    );
    expect(
      DueCustomerService.filter(customers, filter: DueFilter.next7, now: now)
          .map((Customer e) => e.id),
      <int>[3],
    );
    expect(
      DueCustomerService.filter(customers, filter: DueFilter.next30, now: now)
          .map((Customer e) => e.id),
      <int>[3, 4],
    );
    expect(
      DueCustomerService.filter(customers, filter: DueFilter.all, now: now)
          .length,
      5,
    );
  });

  test('摘要只统计真实客户，排序逾期优先', () {
    final List<Customer> customers = <Customer>[
      _customer(id: 1, contactAt: '2026-12-20T08:00:00.000'),
      _customer(id: 2, contactAt: '2026-12-01T09:00:00.000'),
      _customer(id: 3, contactAt: '2026-12-09T08:00:00.000'),
      _customer(
        id: 4,
        extra: '"batchId":"b1","category":"dial_task"',
      ),
    ];

    final DueSummary summary = DueCustomerService.summary(customers, now);
    expect(summary.total, 3);
    expect(summary.overdue, 1);
    expect(summary.today, 1);
    expect(summary.next7, 0);

    final List<Customer> sorted =
        DueCustomerService.filter(customers, filter: DueFilter.all, now: now);
    expect(sorted.map((Customer e) => e.id).toList(), <int>[2, 3, 1]);
  });

  test('状态文案：逾期 n 天 / 今天 / n 天后', () {
    expect(
      DueCustomerService.statusLabel(
        _customer(id: 1, contactAt: '2026-12-06T08:00:00.000'),
        now,
      ),
      '逾期 3 天',
    );
    expect(
      DueCustomerService.statusLabel(
        _customer(id: 2, contactAt: '2026-12-09T08:00:00.000'),
        now,
      ),
      '今天',
    );
    expect(
      DueCustomerService.statusLabel(
        _customer(id: 3, contactAt: '2026-12-12T08:00:00.000'),
        now,
      ),
      '3 天后',
    );
  });
}
