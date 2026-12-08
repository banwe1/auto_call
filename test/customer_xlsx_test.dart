import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:auto_call/services/CustomerXlsxService.dart';
import 'package:auto_call/services/NumberMeta.dart';
import 'package:auto_call/viewmodels/Customer.dart';

void main() {
  test('导出再导入可还原关键字段与标签', () {
    final Customer c1 = Customer()
      ..id = 1
      ..name = '张三'
      ..phone = '13800138000'
      ..tag = '客户'
      ..rating = 1
      ..createdAt = DateTime(2026, 12, 8, 9)
      ..note = '{"type":"A","plot":"金地","room":"801","area":"88",'
          '"contactAt":"2026-12-08T10:00:00.000","intervalDays":30}';
    NumberMeta.addRecord(c1, '已电话沟通', at: DateTime(2026, 12, 8, 10, 30));
    NumberMeta.addRecord(
      c1,
      '电话2沟通',
      at: DateTime(2026, 12, 8, 11, 30),
      phoneSlot: 2,
    );

    final Customer c2 = Customer()
      ..id = 2
      ..name = '李四'
      ..phone = '13900139000'
      ..tag = '到店'
      ..rating = 1
      ..createdAt = DateTime(2026, 12, 8, 9)
      ..note = '{"type":"C","contactAt":"2026-12-01T09:00:00.000",'
          '"intervalDays":0}';

    final bytes = CustomerXlsxService.buildBytes(<Customer>[c1, c2]);
    expect(bytes.isNotEmpty, isTrue);

    final CustomerImportResult result = CustomerXlsxService.parse(bytes);
    expect(result.total, 2);
    expect(result.perSheet['客户'], 1);
    expect(result.perSheet['到店'], 1);

    final CustomerDraft draft1 =
        result.drafts.firstWhere((CustomerDraft d) => d.phone == '13800138000');
    expect(draft1.name, '张三');
    expect(draft1.label, '客户');
    expect(draft1.type, 'A');
    expect(draft1.plot, '金地');
    expect(draft1.intervalDays, 30);
    expect(draft1.contactAt, DateTime(2026, 12, 8, 11, 30));
    expect(draft1.records.length, 1);
    expect(draft1.records.first.text, '已电话沟通');
    expect(draft1.records2.length, 1);
    expect(draft1.records2.first.text, '电话2沟通');

    final CustomerDraft draft2 =
        result.drafts.firstWhere((CustomerDraft d) => d.phone == '13900139000');
    expect(draft2.type, 'C');
    expect(draft2.label, '到店');
  });

  test('模板包含 10 个标签工作表且表头 14 列', () {
    final bytes = CustomerXlsxService.buildTemplateBytes();
    final Excel excel = Excel.decodeBytes(bytes);

    expect(excel.tables.length, 10);
    expect(
      excel.tables.keys.toList(),
      containsAll(<String>[
        '客户',
        '到店',
        '已签',
        '微信',
        '外地',
        '春节',
        '自定义标签1',
        '自定义标签4',
      ]),
    );
    final List<List<Data?>> rows = excel.tables['客户']!.rows;
    final int headerCount = rows.first
        .map((Data? e) => e?.value?.toString())
        .where((String? e) => e != null && e.isNotEmpty)
        .length;
    expect(headerCount, 14);
  });

  test('旧 13 列表格导入后进入电话1，电话2记录为空', () {
    final Excel excel = Excel.createExcel();
    final Sheet sheet = excel['客户'];
    sheet.appendRow(
      CustomerXlsxService.HEADERS
          .take(13)
          .map<CellValue?>((String h) => TextCellValue(h))
          .toList(),
    );
    sheet.appendRow(<CellValue?>[
      DateTimeCellValue.fromDateTime(DateTime(2026, 12, 8, 10)),
      const IntCellValue(30),
      TextCellValue(''), // ignore: prefer_const_constructors
      TextCellValue('张三'),
      TextCellValue('金地'),
      TextCellValue('801'),
      TextCellValue('男'),
      TextCellValue('88'),
      TextCellValue('13800138000'),
      TextCellValue(''),
      TextCellValue('备注'),
      TextCellValue('2026/12/08 10:30:00：旧记录'),
      TextCellValue('A'),
    ]);
    final Uint8List bytes = Uint8List.fromList(excel.encode()!);

    final CustomerImportResult result = CustomerXlsxService.parse(bytes);
    expect(result.total, 1);
    final CustomerDraft draft = result.drafts.first;
    expect(draft.phone, '13800138000');
    expect(draft.records.length, 1);
    expect(draft.records.first.text, '旧记录');
    expect(draft.records2, isEmpty);
  });
}
