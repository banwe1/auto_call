import 'package:flutter_test/flutter_test.dart';

import 'package:auto_call/constants/AppConstants.dart';
import 'package:auto_call/services/CustomerLabelOptions.dart';
import 'package:auto_call/services/DueCustomerIndexService.dart';
import 'package:auto_call/services/DueCustomerService.dart';
import 'package:auto_call/viewmodels/Customer.dart';

Customer _customer({
  required int id,
  required String name,
  required String tag,
  String? contactAt,
  int interval = 0,
  String? extra,
}) =>
    Customer()
      ..id = id
      ..name = name
      ..phone = '13800138${id.toString().padLeft(3, '0')}'
      ..tag = tag
      ..createdAt = DateTime(2026, 12, 1, 9)
      ..rating = 1
      ..note = '{"contactAt":"$contactAt","intervalDays":$interval'
          '${extra == null ? '' : ',$extra'}}';

void main() {
  final DateTime now = DateTime(2026, 12, 9, 10);

  test('索引按标签分组、排序并跳过任务号码和墓碑', () {
    final List<Customer> customers = <Customer>[
      _customer(
        id: 1,
        name: '张三',
        tag: '到店',
        contactAt: '2026-12-01T09:00:00.000',
      ),
      _customer(
        id: 2,
        name: '李四',
        tag: '微信',
        contactAt: '2026-12-09T08:00:00.000',
        extra: '"remark":"重点客户"',
      ),
      _customer(
        id: 3,
        name: '王五',
        tag: '到店',
        contactAt: '2026-12-10T08:00:00.000',
      ),
      _customer(
        id: 4,
        name: '赵六',
        tag: '已签',
        contactAt: '2026-12-20T08:00:00.000',
      ),
      _customer(
        id: 5,
        name: '任务号码',
        tag: '客户',
        contactAt: '2026-12-01T09:00:00.000',
        extra: '"contactUid":"u1"',
      ),
      _customer(
        id: 6,
        name: '已删除',
        tag: '客户',
        contactAt: '2026-12-01T09:00:00.000',
        extra: '"deletedAt":"2026-12-05T09:00:00.000"',
      ),
    ];

    final DueCustomerIndex index = DueCustomerIndexService.build(customers);

    expect(index.total, 4);
    expect(index.countOf(AppConstants.LABEL_ALL_LABELS), 4);
    expect(index.countOf('到店'), 2);
    expect(index.countOf('微信'), 1);
    expect(index.labels, containsAll(<String>['到店', '微信', '已签']));

    expect(
      index
          .filter(
            label: '到店',
            due: DueFilter.all,
            now: now,
          )
          .map((DueCustomerEntry e) => e.customer.id),
      <int>[1, 3],
    );
    expect(
      index
          .filter(
            label: '到店',
            due: DueFilter.overdue,
            now: now,
          )
          .map((DueCustomerEntry e) => e.customer.id),
      <int>[1],
    );
    expect(
      index
          .filter(
            label: AppConstants.LABEL_ALL_LABELS,
            due: DueFilter.today,
            now: now,
          )
          .map((DueCustomerEntry e) => e.customer.id),
      <int>[2],
    );
    expect(
      index
          .filter(
            label: AppConstants.LABEL_ALL_LABELS,
            due: DueFilter.all,
            now: now,
            keyword: '重点',
          )
          .map((DueCustomerEntry e) => e.customer.id),
      <int>[2],
    );

    final DueSummary summary = index.summaryFor('到店', now);
    expect(summary.total, 2);
    expect(summary.overdue, 1);
    expect(summary.today, 0);
    expect(summary.next7, 1);
  });

  test('损坏备注仍按创建时间索引', () {
    final Customer broken = Customer()
      ..id = 7
      ..name = '损坏备注'
      ..phone = '13800138007'
      ..tag = '客户'
      ..createdAt = DateTime(2026, 12, 9, 9)
      ..rating = 1
      ..note = '{bad json';

    final DueCustomerIndex index =
        DueCustomerIndexService.build(<Customer>[broken]);

    expect(index.total, 1);
    final DueCustomerEntry entry = index.all.single;
    expect(entry.nextContact, DateTime(2026, 12, 9, 9));
    expect(entry.label, '客户');
    expect(entry.type, AppConstants.DEFAULT_CUSTOMER_TYPE);
  });

  test('标签候选：默认标签 + 标签库 + 客户实际标签去重', () {
    final List<String> options = CustomerLabelOptions.build(
      libraryTags: <String>['到店', '已签', '微信'],
      usedLabels: <String>['客户', '微信', '临时标签'],
    );

    expect(options, <String>['客户', '到店', '已签', '微信', '临时标签']);
  });

  test('1 万条客户索引构建与标签筛选', () {
    final List<Customer> customers = List<Customer>.generate(10000, (int i) {
      final int day = i % 20 + 1;
      return _customer(
        id: i + 1,
        name: '客户$i',
        tag: i.isEven ? '到店' : '微信',
        contactAt: '2026-12-${day.toString().padLeft(2, '0')}T09:00:00.000',
      );
    });

    final DueCustomerIndex index = DueCustomerIndexService.build(customers);

    expect(index.total, 10000);
    expect(index.countOf('到店'), 5000);
    expect(index.countOf('微信'), 5000);
    expect(
      index
          .filter(
            label: '到店',
            due: DueFilter.all,
            now: now,
          )
          .length,
      5000,
    );
  });
}
