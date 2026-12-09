import 'package:flutter_test/flutter_test.dart';

import 'package:auto_call/services/CustomerBatchService.dart';
import 'package:auto_call/services/NumberMeta.dart';
import 'package:auto_call/viewmodels/Customer.dart';

Customer _source({
  required int id,
  required String phone,
  String? phone2,
  String name = '张三',
}) =>
    Customer()
      ..id = id
      ..name = name
      ..phone = phone
      ..tag = '客户'
      ..createdAt = DateTime(2026, 12, 8, 9)
      ..rating = 1
      ..note = phone2 == null ? null : '{"backupPhone":"$phone2"}';

void main() {
  test('每个客户生成电话1/电话2 任务记录并关联原客户', () {
    final BatchAddResult result = CustomerBatchService.build(
      customers: <Customer>[
        _source(id: 1, phone: '13800138000', phone2: '13900139000')
      ],
      batchId: 'b1',
      batchName: '客户任务',
      now: DateTime(2026, 12, 8, 10),
    );

    expect(result.added, 2);
    expect(result.skipped, 0);
    final Customer phone1 =
        result.records.firstWhere((Customer e) => e.phone == '13800138000');
    final Customer phone2 =
        result.records.firstWhere((Customer e) => e.phone == '13900139000');
    expect(NumberMeta.profileIdOf(phone1), '1');
    expect(NumberMeta.contactUidOf(phone1), isNotEmpty);
    expect(NumberMeta.contactUidOf(phone2), NumberMeta.contactUidOf(phone1));
    expect(NumberMeta.phoneSlotOf(phone1), 1);
    expect(NumberMeta.phoneSlotOf(phone2), 2);
    expect(NumberMeta.isCustomer(phone1), isFalse);
  });

  test('关闭电话2 时只生成电话1；号码重复时跳过', () {
    final Customer source =
        _source(id: 1, phone: '13800138000', phone2: '13800138000');
    final BatchAddResult result = CustomerBatchService.build(
      customers: <Customer>[source, source],
      batchId: 'b1',
      batchName: '客户任务',
      now: DateTime(2026, 12, 8, 10),
      includePhone2: true,
      existingPhones: <String>{'13700137000'},
    );

    expect(result.added, 1);
    expect(result.skipped, 1);
    expect(result.records.single.phone, '13800138000');
    expect(result.records.single.note, contains('"phoneSlot":1'));
  });

  test('预览数量与生成数量一致', () {
    final List<Customer> customers = <Customer>[
      _source(id: 1, phone: '13800138000', phone2: '13900139000'),
      _source(id: 2, phone: '13800138000'),
    ];
    expect(
      CustomerBatchService.countAvailable(customers: customers),
      2,
    );
    final BatchAddResult result = CustomerBatchService.build(
      customers: customers,
      batchId: 'b1',
      batchName: '客户任务',
      now: DateTime(2026, 12, 8, 10),
    );
    expect(result.added, 2);
    expect(result.skipped, 1);
  });

  test('重复号码分组：同一客户电话1=电话2 不算重复，跨客户算重复', () {
    final List<Customer> customers = <Customer>[
      _source(id: 1, phone: '13800138000', phone2: '13800138000'),
      _source(id: 2, phone: '13800138000'),
      _source(id: 3, phone: '13700137000', phone2: '13900139000'),
      _source(id: 4, phone: '13900139000'),
    ];
    final List<DuplicatePhoneGroup> groups =
        CustomerBatchService.findDuplicateGroups(customers: customers);
    expect(groups.length, 2);
    expect(groups.first.phone, '13800138000');
    expect(groups.first.customers.length, 2);
    expect(
      groups.map((DuplicatePhoneGroup e) => e.phone),
      <String>['13800138000', '13900139000'],
    );
  });

  test('重复号码策略：跳过全部时不生成任何重复号码', () {
    final List<Customer> customers = <Customer>[
      _source(id: 1, phone: '13800138000'),
      _source(id: 2, phone: '13800138000'),
    ];
    final BatchAddResult result = CustomerBatchService.build(
      customers: customers,
      batchId: 'b1',
      batchName: '客户任务',
      now: DateTime(2026, 12, 8, 10),
      duplicatePolicy: DuplicatePhonePolicy.skipAll,
    );
    expect(result.added, 0);
    expect(result.skipped, 2);
  });
}
