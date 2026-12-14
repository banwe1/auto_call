import 'dart:convert';
import 'dart:typed_data';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/import/pc_contact_importer.dart';
import 'package:auto_call_pc/pc_hub/import/pc_import_models.dart';
import 'package:auto_call_pc/pc_hub/pc_xlsx_fixed_template.dart';
import 'package:flutter_test/flutter_test.dart';

CustomerContact _contact() {
  return CustomerContact(
    uid: 'u1',
    name: '张三',
    phone: '13800138000',
    phone2: '13900139000',
    tag: '微信',
    rating: 1,
    createdAt: DateTime.utc(2026, 12, 1, 9),
    note: <String, dynamic>{
      'uid': 'u1',
      'contactAt': '2026-12-08T10:00:00.000',
      'intervalDays': 30,
      'type': 'B',
      'remark': '重点客户',
      'records': <Map<String, dynamic>>[
        <String, dynamic>{'at': '2026-12-08T10:30:00.000', 'text': '电话1记录'},
      ],
      'records2': <Map<String, dynamic>>[
        <String, dynamic>{'at': '2026-12-08T11:30:00.000', 'text': '电话2记录'},
      ],
    },
    version: 1,
    updatedAt: DateTime.utc(2026, 12, 9, 10),
  );
}

Uint8List _csv(String text) => Uint8List.fromList(utf8.encode(text));

void main() {
  test('xlsx 往返：字段/记录/标签保留', () {
    final Uint8List bytes = PcXlsxFixedTemplate.build(
      contacts: <CustomerContact>[_contact()],
      now: DateTime(2026, 12, 9),
    );
    final PcContactImportResult r = PcContactImporter.importBytes(
      bytes,
      fileName: 'x.xlsx',
    );
    expect(r.validCount, 1);
    final CustomerContact c = r.contacts.single;
    expect(c.uid, 'u1');
    expect(c.name, '张三');
    expect(c.phone, '13800138000');
    expect(c.phone2, '13900139000');
    expect(c.tag, '微信');
    expect(c.note['type'], 'B');
    expect(c.note['intervalDays'], 30);
    expect(c.note['remark'], '重点客户');
    expect('${c.note['contactAt']}', startsWith('2026-12-08'));
    final List<dynamic> recs = c.note['records'] as List<dynamic>;
    expect((recs.single as Map<String, dynamic>)['text'], '电话1记录');
    final List<dynamic> recs2 = c.note['records2'] as List<dynamic>;
    expect((recs2.single as Map<String, dynamic>)['text'], '电话2记录');
  });

  test('CSV：号码清洗 + 坏行跳过不阻断', () {
    const String text = '姓名,电话1,电话2\n张三,138-0013-8000,abc\n李四,123,13900139000';
    final PcContactImportResult r = PcContactImporter.importBytes(
      _csv(text),
      fileName: 'a.csv',
    );
    expect(r.validCount, 1);
    expect(r.skippedCount, 1);
    final CustomerContact c = r.contacts.single;
    expect(c.name, '张三');
    expect(c.phone, '13800138000');
    expect(c.phone2, isNull); // H 列 abc 非法→置空，行仍导入
    expect(r.skippedDetails.single.row, 3); // 李四为数据第 2 行 → Excel 行 3
  });

  test('CSV：X/Y/Z 通话记录 + 其他信息 + phone3 清洗', () {
    const String text =
        '姓名,电话1,电话3,电话1通话记录,其他信息①\n'
        '王五,13800138000,137-0013-7000,2026-12-13-09:30-00/05/42,备注A';
    final PcContactImportResult r = PcContactImporter.importBytes(
      _csv(text),
      fileName: 'b.csv',
    );
    final CustomerContact c = r.contacts.single;
    expect(c.note['phone3'], '13700137000');
    final List<dynamic> logs = c.note['callLog1'] as List<dynamic>;
    expect(logs.length, 1);
    expect((logs.single as Map<String, dynamic>)['durationSec'], 342);
    expect(c.note['extra1'], '备注A');
  });
}
