import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/contact_grid_adapter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trina_grid/trina_grid.dart';

void main() {
  final DateTime createdAt = DateTime(2026, 12, 1, 9, 30);

  CustomerContact sample({int version = 3, String phone = '13800000000'}) {
    return CustomerContact(
      uid: 'uid-1',
      name: '张三',
      phone: phone,
      phone2: '13900000000',
      tag: '客户',
      rating: 1,
      createdAt: createdAt,
      note: <String, dynamic>{
        'uid': 'uid-1',
        'type': 'B',
        'remark': '老客户',
        'intervalDays': 7,
        'contactAt': '2026-12-01T08:00:00.000',
      },
      version: version,
      updatedAt: createdAt,
    );
  }

  test('newDraft 生成空白草稿', () {
    final CustomerContact draft = ContactGridAdapter.newDraft(now: createdAt);
    expect(draft.uid, isNotEmpty);
    expect(draft.phone, isEmpty);
    expect(draft.version, 0);
    expect(draft.note['type'], 'A');
  });

  test('toRow 映射所有列与派生列', () {
    final TrinaRow row = ContactGridAdapter.toRow(sample());
    expect(row.cells[ContactGridFields.name]!.value, '张三');
    expect(row.cells[ContactGridFields.phone]!.value, '13800000000');
    expect(row.cells[ContactGridFields.phone2]!.value, '13900000000');
    expect(row.cells[ContactGridFields.type]!.value, 'B');
    expect(row.cells[ContactGridFields.remark]!.value, '老客户');
    expect(row.cells[ContactGridFields.contactAt]!.value, '2026-12-01');
    expect(row.cells[ContactGridFields.intervalDays]!.value, 7);
    expect(row.cells[ContactGridFields.nextAt]!.value, '2026-12-08');
    expect(row.cells[ContactGridFields.updatedAt]!.value, isNotEmpty);
  });

  test('contactFromRow 只按持久化版本 +1', () {
    final CustomerContact base = sample(version: 5);
    final TrinaRow row = ContactGridAdapter.toRow(base);
    row.cells[ContactGridFields.phone]!.value = '13700000000';
    row.cells[ContactGridFields.name]!.value = '李四';
    row.cells[ContactGridFields.intervalDays]!.value = 14;

    final DateTime now = DateTime(2026, 12, 10, 11, 0);
    final CustomerContact? updated = ContactGridAdapter.contactFromRow(
      row: row,
      base: base,
      now: now,
    );
    expect(updated, isNotNull);
    expect(updated!.uid, 'uid-1');
    expect(updated.phone, '13700000000');
    expect(updated.name, '李四');
    expect(updated.version, 6);
    expect(updated.updatedAt, now);
    expect(updated.note['intervalDays'], 14);
    expect(
      ContactGridAdapter.parseDate('${updated.note['contactAt']}'),
      DateTime(2026, 12, 1),
    );
  });

  test('电话为空不落库', () {
    final CustomerContact base = sample();
    final TrinaRow row = ContactGridAdapter.toRow(base);
    row.cells[ContactGridFields.phone]!.value = '   ';
    expect(
      ContactGridAdapter.contactFromRow(
        row: row,
        base: base,
        now: DateTime.now(),
      ),
      isNull,
    );
  });

  test('parseDate 支持多种格式并拒绝非法日期', () {
    expect(ContactGridAdapter.parseDate('2026-02-03'), DateTime(2026, 2, 3));
    expect(ContactGridAdapter.parseDate('2026/2/3'), DateTime(2026, 2, 3));
    expect(ContactGridAdapter.parseDate('2026-02-31'), isNull);
    expect(ContactGridAdapter.parseDate('abc'), isNull);
    expect(ContactGridAdapter.parseDate(''), isNull);
  });

  test('nextContactAt 与 reminderText', () {
    final DateTime next = ContactGridAdapter.nextContactAt(sample())!;
    expect(next, DateTime(2026, 12, 8));
    expect(
      ContactGridAdapter.reminderText(next, today: DateTime(2026, 12, 10)),
      '逾期2天',
    );
    expect(
      ContactGridAdapter.reminderText(
        DateTime(2026, 12, 10),
        today: DateTime(2026, 12, 10),
      ),
      '今天',
    );
    expect(
      ContactGridAdapter.reminderText(
        DateTime(2026, 12, 11),
        today: DateTime(2026, 12, 10),
      ),
      '1天后',
    );
  });
}
