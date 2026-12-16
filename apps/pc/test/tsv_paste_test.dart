import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/tsv_paste.dart';
import 'package:flutter_test/flutter_test.dart';

CustomerContact buildContact({
  required String uid,
  required String phone,
  String name = '老王',
  String tag = '客户',
  int version = 3,
}) {
  return CustomerContact(
    uid: uid,
    name: name,
    phone: phone,
    tag: tag,
    rating: 1,
    createdAt: DateTime(2026, 1, 1),
    note: <String, dynamic>{'uid': uid, 'type': 'A', 'intervalDays': 7},
    version: version,
    updatedAt: DateTime(2026, 2, 1),
  );
}

void main() {
  group('TsvPaste.parse', () {
    test('按 CRLF 拆行，忽略末尾空行', () {
      final List<List<String>> rows = TsvPaste.parse(
        '张三\t13800000001\tA\r\n李四\t13800000002\tB\r\n\r\n',
      );
      expect(rows.length, 2);
      expect(rows.first, <String>['张三', '13800000001', 'A']);
      expect(rows.last, <String>['李四', '13800000002', 'B']);
    });

    test('双引号包裹的单元格可含制表符、换行与转义引号', () {
      final List<List<String>> rows = TsvPaste.parse(
        '"张\t三"\t13800000001\t"第一行\n第二行"\t"""重点""客户"\n',
      );
      expect(rows.length, 1);
      expect(rows.single.length, 4);
      expect(rows.single[0], '张\t三');
      expect(rows.single[2], '第一行\n第二行');
      expect(rows.single[3], '"重点"客户');
    });

    test('兼容 BOM，列数不足时按实际列返回', () {
      final List<List<String>> rows = TsvPaste.parse('\uFEFF王五\t13800000003\n');
      expect(rows.single, <String>['王五', '13800000003']);
      expect(TsvPaste.parse(''), isEmpty);
      expect(TsvPaste.parse(' \t \n'), isEmpty);
    });
  });

  group('TsvPaste.toContacts', () {
    test('电话为空的行跳过，其余按新增统计并写入列值', () {
      final DateTime now = DateTime(2026, 12, 10, 9, 0);
      final TsvPasteResult result = TsvPaste.toContacts(
        <List<String>>[
          <String>[
            '赵六',
            '13800000004',
            '',
            'b',
            '重点',
            '下周一回访',
            '2026-12-12',
            '3',
          ],
          <String>['没有电话', '', '', '', '', '', '', ''],
        ],
        existing: const <CustomerContact>[],
        now: now,
      );
      expect(result.contacts.length, 1);
      expect(result.added, 1);
      expect(result.updated, 0);
      expect(result.skipped, 1);

      final CustomerContact contact = result.contacts.single;
      expect(contact.name, '赵六');
      expect(contact.phone, '13800000004');
      expect(contact.phone2, isNull);
      expect(contact.tag, '重点');
      expect(contact.note['type'], 'B');
      expect(contact.note['remark'], '下周一回访');
      expect(contact.note['intervalDays'], 3);
      expect(
        contact.note['contactAt'],
        DateTime(2026, 12, 12).toIso8601String(),
      );
      expect(contact.version, 1);
      expect(contact.updatedAt, now);
    });

    test('同电话的已有记录按更新处理，保留 UID/创建时间且版本 +1', () {
      final CustomerContact existing = buildContact(
        uid: 'c_existing_1',
        phone: '138-0000-0005',
        name: '旧名字',
        version: 3,
      );
      final DateTime now = DateTime(2026, 12, 10, 10, 0);
      final TsvPasteResult result = TsvPaste.toContacts(
        <List<String>>[
          <String>['新名字', '13800000005', '13900000005', 'D', '', '', '', ''],
        ],
        existing: <CustomerContact>[existing],
        now: now,
      );
      expect(result.added, 0);
      expect(result.updated, 1);

      final CustomerContact contact = result.contacts.single;
      expect(contact.uid, 'c_existing_1');
      expect(contact.name, '新名字');
      expect(contact.phone2, '13900000005');
      expect(contact.tag, '客户');
      expect(contact.createdAt, DateTime(2026, 1, 1));
      expect(contact.version, 4);
      expect(contact.updatedAt, now);
      // 粘贴未给出的联系时间要清掉，避免沿用旧值造成误排序。
      expect(contact.note.containsKey('contactAt'), isFalse);
    });

    test('间隔不再收敛上限，非法日期不写入', () {
      final TsvPasteResult result = TsvPaste.toContacts(
        <List<String>>[
          <String>['钱七', '13800000006', '', 'A', '客户', '', '不是日期', '999999'],
        ],
        existing: const <CustomerContact>[],
        now: DateTime(2026, 12, 10),
      );
      final CustomerContact contact = result.contacts.single;
      expect(contact.note['intervalDays'], 999999);
      expect(contact.note.containsKey('contactAt'), isFalse);
    });

    test('间隔允许为负', () {
      final TsvPasteResult result = TsvPaste.toContacts(
        <List<String>>[
          <String>['孙八', '13800000007', '', 'A', '客户', '', '', '-5'],
        ],
        existing: const <CustomerContact>[],
        now: DateTime(2026, 12, 10),
      );
      expect(result.contacts.single.note['intervalDays'], -5);
    });
  });
}
