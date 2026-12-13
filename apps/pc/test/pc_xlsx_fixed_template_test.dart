import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/pc_xlsx_fixed_template.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';

CustomerContact _contact() {
  return CustomerContact(
    uid: 'u1',
    name: '金地801张三88',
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

CustomerContact _tagged(String uid, String tag) {
  return CustomerContact(
    uid: uid,
    name: '客户$uid',
    phone: '1380000000$uid',
    tag: tag,
    rating: 1,
    createdAt: DateTime.utc(2026, 12, 1, 9),
    note: <String, dynamic>{'uid': uid, 'type': 'A'},
    version: 1,
    updatedAt: DateTime.utc(2026, 12, 9, 10),
  );
}

void main() {
  test('固定模板生成可解码的 xlsx，包含公式与隐藏预留列', () {
    final Uint8List bytes = PcXlsxFixedTemplate.build(
      contacts: <CustomerContact>[_contact()],
      now: DateTime(2026, 12, 9),
    );

    final Archive archive = ZipDecoder().decodeBytes(bytes);
    final ArchiveFile sheetFile = archive.files.firstWhere(
      (ArchiveFile file) => file.name == 'xl/worksheets/sheet1.xml',
    );
    final String xml = utf8.decode(sheetFile.content as List<int>);
    expect(xml, contains('<f>A2+B2</f>'));
    expect(xml, contains('TODAY()'));
    expect(xml, contains('电话1记录'));
    expect(xml, contains('电话2记录'));
    expect(xml, contains('hidden="1"'));
    expect(xml, contains('其他信息①'));
    expect(xml, contains('sqref="D2:D2"'));

    final Excel excel = Excel.decodeBytes(bytes);
    // 导出按标签分工作表（本例 tag=微信，没有「客户」表）。
    final Sheet sheet = excel['微信'];
    expect(
      sheet.cell(CellIndex.indexByString('E2')).value?.toString(),
      '金地801张三88',
    );
    final CellValue? c2 = sheet.cell(CellIndex.indexByString('C2')).value;
    expect(c2, isA<FormulaCellValue>());
    expect((c2! as FormulaCellValue).formula, 'A2+B2');
    final CellValue? d2 = sheet.cell(CellIndex.indexByString('D2')).value;
    expect(d2, isA<FormulaCellValue>());
    expect((d2! as FormulaCellValue).formula, contains('TODAY'));
    // 新布局：L 客户类型 / M–O 其他信息 / P 更新时间 / Q 备注 / R UID（隐藏）。
    expect(sheet.cell(CellIndex.indexByString('L1')).value.toString(), '客户类型');
    expect(sheet.cell(CellIndex.indexByString('M1')).value.toString(), '其他信息①');
    expect(sheet.cell(CellIndex.indexByString('L2')).value.toString(), 'B');
    expect(sheet.cell(CellIndex.indexByString('Q2')).value.toString(), '重点客户');
    expect(sheet.cell(CellIndex.indexByString('R2')).value.toString(), 'u1');
  });

  test('固定模板可反向解析，保留 UID、电话、类型与记录', () {
    final Uint8List bytes = PcXlsxFixedTemplate.build(
      contacts: <CustomerContact>[_contact()],
      now: DateTime(2026, 12, 9),
    );
    final List<CustomerContact> parsed = PcXlsxFixedTemplate.parse(bytes);
    expect(parsed, hasLength(1));
    final CustomerContact item = parsed.single;
    expect(item.uid, 'u1');
    expect(item.name, '金地801张三88');
    expect(item.phone, '13800138000');
    expect(item.phone2, '13900139000');
    expect(item.tag, '微信');
    expect(item.version, 1);
    expect(item.note['type'], 'B');
    expect(item.note['intervalDays'], 30);
    expect(item.note['remark'], '重点客户');
    expect('${item.note['contactAt']}', startsWith('2026-12-08'));
    final List<dynamic> records = item.note['records'] as List<dynamic>;
    expect((records.single as Map<String, dynamic>)['text'], '电话1记录');
    final List<dynamic> records2 = item.note['records2'] as List<dynamic>;
    expect((records2.single as Map<String, dynamic>)['text'], '电话2记录');
  });

  test('按标签分工作表导出，「客户」排第一，多表可合并解析', () {
    final Uint8List bytes = PcXlsxFixedTemplate.build(
      contacts: <CustomerContact>[
        _contact(),
        _tagged('2', '客户'),
        _tagged('3', 'VIP'),
      ],
      now: DateTime(2026, 12, 9),
    );

    final Excel excel = Excel.decodeBytes(bytes);
    expect(excel.tables.keys.toList(), <String>['客户', 'VIP', '微信']);

    final List<CustomerContact> parsed = PcXlsxFixedTemplate.parse(bytes);
    expect(parsed.length, 3);
    final Set<String> tags = parsed
        .map((CustomerContact contact) => contact.tag)
        .toSet();
    expect(tags, <String>{'客户', 'VIP', '微信'});
  });

  test('跟进记录导出为 yyyy/MM/dd：内容，不再带时分秒', () {
    final Uint8List bytes = PcXlsxFixedTemplate.build(
      contacts: <CustomerContact>[_contact()],
      now: DateTime(2026, 12, 9),
    );
    final Archive archive = ZipDecoder().decodeBytes(bytes);
    final ArchiveFile sheetFile = archive.files.firstWhere(
      (ArchiveFile file) => file.name == 'xl/worksheets/sheet1.xml',
    );
    final String xml = utf8.decode(sheetFile.content as List<int>);
    expect(xml, contains('2026/12/08：电话1记录'));
    expect(xml, contains('2026/12/08：电话2记录'));
  });
  test('兼容 WPS 写入 41–44 号本地内置数字格式', () {
    final Uint8List original = PcXlsxFixedTemplate.build(
      contacts: <CustomerContact>[_contact()],
      now: DateTime(2026, 12, 9),
    );
    final Archive source = ZipDecoder().decodeBytes(original);
    final Archive rebuilt = Archive();
    for (final ArchiveFile file in source.files) {
      if (file.name != 'xl/styles.xml') {
        rebuilt.addFile(ArchiveFile(file.name, file.size, file.content));
        continue;
      }
      final String xml = utf8.decode(file.content as List<int>);
      final String patched = xml.replaceFirst(
        RegExp(r'<numFmts count="1">[\s\S]*?</numFmts>'),
        '<numFmts count="3">'
        '<numFmt numFmtId="41" formatCode="_ * #,##0_ ;_ * \\-#,##0_ ;_ * &quot;-&quot;_ ;_ @_ "/>'
        '<numFmt numFmtId="165" formatCode="yyyy/m/d"/>'
        '<numFmt numFmtId="176" formatCode="yyyy\\.mm\\.dd"/>'
        '</numFmts>',
      );
      expect(patched, contains('numFmtId="41"'));
      final List<int> bytes = utf8.encode(patched);
      rebuilt.addFile(ArchiveFile(file.name, bytes.length, bytes));
    }
    final Uint8List patchedBytes = Uint8List.fromList(
      ZipEncoder().encode(rebuilt)!,
    );
    final List<CustomerContact> parsed = PcXlsxFixedTemplate.parse(
      patchedBytes,
    );
    expect(parsed, hasLength(1));
    expect(parsed.single.phone, '13800138000');
    expect(parsed.single.name, '金地801张三88');
  });

  test('兼容无表头、按固定模板列顺序排列的数据行', () {
    final Uint8List original = PcXlsxFixedTemplate.build(
      contacts: <CustomerContact>[_contact()],
      now: DateTime(2026, 12, 9),
    );
    final Archive source = ZipDecoder().decodeBytes(original);
    final Archive rebuilt = Archive();
    for (final ArchiveFile file in source.files) {
      if (file.name != 'xl/worksheets/sheet1.xml') {
        rebuilt.addFile(ArchiveFile(file.name, file.size, file.content));
        continue;
      }
      final String xml = utf8.decode(file.content as List<int>);
      final String withoutHeader = xml.replaceFirst(
        RegExp(r'<row r="1"[^>]*>[\s\S]*?</row>'),
        '',
      );
      expect(withoutHeader, isNot(contains('姓名')));
      final List<int> bytes = utf8.encode(withoutHeader);
      rebuilt.addFile(ArchiveFile(file.name, bytes.length, bytes));
    }
    final Uint8List patchedBytes = Uint8List.fromList(
      ZipEncoder().encode(rebuilt)!,
    );
    final List<CustomerContact> parsed = PcXlsxFixedTemplate.parse(
      patchedBytes,
    );
    expect(parsed, hasLength(1));
    expect(parsed.single.name, '金地801张三88');
    expect(parsed.single.phone, '13800138000');
    expect(parsed.single.phone2, '13900139000');
    expect(parsed.single.tag, '微信');
  });

  test('无表头且多工作表时逐表解析并按表名推断标签', () {
    final Uint8List original = PcXlsxFixedTemplate.build(
      contacts: <CustomerContact>[_contact(), _tagged('3', 'VIP')],
      now: DateTime(2026, 12, 9),
    );
    final Archive source = ZipDecoder().decodeBytes(original);
    final Archive rebuilt = Archive();
    for (final ArchiveFile file in source.files) {
      if (!file.name.startsWith('xl/worksheets/sheet')) {
        rebuilt.addFile(ArchiveFile(file.name, file.size, file.content));
        continue;
      }
      final String xml = utf8.decode(file.content as List<int>);
      final String withoutHeader = xml.replaceFirst(
        RegExp(r'<row r="1"[^>]*>[\s\S]*?</row>'),
        '',
      );
      final List<int> bytes = utf8.encode(withoutHeader);
      rebuilt.addFile(ArchiveFile(file.name, bytes.length, bytes));
    }
    final Uint8List patchedBytes = Uint8List.fromList(
      ZipEncoder().encode(rebuilt)!,
    );
    final List<CustomerContact> parsed = PcXlsxFixedTemplate.parse(
      patchedBytes,
    );
    expect(parsed, hasLength(2));
    expect(
      parsed.map((CustomerContact contact) => contact.tag).toSet(),
      <String>{'VIP', '微信'},
    );
  });
}
