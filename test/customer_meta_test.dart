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

  test('电话1/电话2 跟进记录相互隔离，最新记录取两者较晚', () {
    final Customer customer = _customer();
    NumberMeta.addRecord(customer, '电话1记录', at: DateTime(2026, 1, 1, 9));
    NumberMeta.addRecord(
      customer,
      '电话2记录',
      at: DateTime(2026, 1, 2, 9),
      phoneSlot: 2,
    );

    expect(NumberMeta.recordsOf(customer).length, 1);
    expect(NumberMeta.recordsOf(customer).first.text, '电话1记录');
    expect(NumberMeta.recordsOf(customer, phoneSlot: 2).length, 1);
    expect(NumberMeta.lastRecordOf(customer)!.text, '电话1记录');
    expect(NumberMeta.lastRecordOf(customer, phoneSlot: 2)!.text, '电话2记录');
    expect(NumberMeta.latestRecordOf(customer)!.text, '电话2记录');
    expect(NumberMeta.latestRecordSlotOf(customer), 2);
    expect(NumberMeta.contactAtOf(customer), DateTime(2026, 1, 2, 9));
  });

  test('任务号码通过 contactUid / profileId 关联原客户，不进入客户列表', () {
    final Customer customer = _customer(
      note: '{"contactUid":"u1","profileId":"1","phoneSlot":2,'
          '"batchId":"b1"}',
    );
    expect(NumberMeta.contactUidOf(customer), 'u1');
    expect(NumberMeta.profileIdOf(customer), '1');
    expect(NumberMeta.phoneSlotOf(customer), 2);
    expect(NumberMeta.isTaskNumber(customer), isTrue);
    expect(NumberMeta.isCustomer(customer), isFalse);
  });

  test('UID 稳定，保存时版本递增并刷新更新时间', () {
    final Customer customer = _customer();
    final String uid = NumberMeta.ensureUid(customer);
    expect(uid.length, 32);
    expect(NumberMeta.ensureUid(customer), uid);
    expect(NumberMeta.versionOf(customer), 0);

    NumberMeta.prepareForSave(
      customer,
      at: DateTime(2026, 12, 9, 10, 30),
    );
    expect(NumberMeta.versionOf(customer), 1);
    expect(NumberMeta.updatedAtOf(customer), DateTime(2026, 12, 9, 10, 30));
    NumberMeta.prepareForSave(customer);
    expect(NumberMeta.versionOf(customer), 2);
  });

  test('旧资料迁移：楼盘/房号/姓名/面积合并，性别移除', () {
    final Customer customer = _customer(
      note: '{"plot":"金地","room":"801","area":"88","sex":"male"}',
    );
    expect(NumberMeta.migrateLegacyProfile(customer), isTrue);
    expect(customer.name, '金地801张三88');
    expect(NumberMeta.raw(customer).containsKey('plot'), isFalse);
    expect(NumberMeta.raw(customer).containsKey('sex'), isFalse);
    expect(NumberMeta.migrateLegacyProfile(customer), isFalse);
  });

  test('软删除写入 deletedAt', () {
    final Customer customer = _customer();
    NumberMeta.markDeleted(customer, at: DateTime(2026, 12, 9, 11));
    expect(NumberMeta.isDeleted(customer), isTrue);
    expect(NumberMeta.deletedAtOf(customer), DateTime(2026, 12, 9, 11));
  });

  test('拨打结果同步联络时间', () {
    final Customer customer = _customer();
    NumberMeta.recordDialResult(
      customer,
      connected: true,
      durationSec: 90,
      dialedAt: DateTime(2026, 1, 3, 10),
    );
    expect(NumberMeta.contactAtOf(customer), DateTime(2026, 1, 3, 10));
    expect(NumberMeta.dialCountOf(customer), 1);
    expect(NumberMeta.durationSecOf(customer), 90);
  });
}
