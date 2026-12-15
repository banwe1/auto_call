import 'package:auto_call_contract/auto_call_contract.dart';

import 'table/contact_records_view_model.dart';

/// 生成固定模板的 `xl/worksheets/sheet1.xml`。
///
/// 列映射：
/// A 联系时间 / B 间隔 / C 下次联系 / D 提醒 / E 姓名 /
/// F 电话1 / G 电话1记录 / H 电话2 / I 电话2记录 /
/// J 电话3 / K 电话3记录 / L 客户类型 / M–O 其他信息①②③（预留）/
/// P 更新时间 / Q 备注；R–V 隐藏同步元数据（UID/版本/删除/创建），W–AF 预留。
class PcXlsxSheet {
  PcXlsxSheet._();

  static const List<String> headers = <String>[
    '联系时间',
    '间隔（天）',
    '下次联系',
    '提醒',
    '姓名',
    '电话1',
    '电话1跟进记录',
    '电话2',
    '电话2跟进记录',
    '电话3',
    '电话3跟进记录',
    '客户类型',
    '其他信息①',
    '其他信息②',
    '其他信息③',
    '更新时间',
    '备注',
    'UID',
    '版本',
    '删除时间',
    '创建时间',
  ];

  static String build({
    required List<CustomerContact> contacts,
    DateTime? now,
    bool selected = true,
  }) {
    final DateTime today = now ?? DateTime.now();
    final List<String> rows = <String>[_headerRow()];
    for (int i = 0; i < contacts.length; i++) {
      rows.add(_dataRow(contacts[i], today, i + 2));
    }
    final int lastRow = contacts.isEmpty ? 1 : contacts.length + 1;
    final int conditionLast = lastRow < 2 ? 2 : lastRow;
    return '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <dimension ref="A1:AF$lastRow"/>
  <sheetViews>
    <sheetView tabSelected="${selected ? 1 : 0}" workbookViewId="0">
      <pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/>
      <selection pane="bottomLeft" activeCell="A2" sqref="A2"/>
    </sheetView>
  </sheetViews>
  <sheetFormatPr defaultRowHeight="15"/>
  <cols>
    <col min="1" max="1" width="22" customWidth="1"/>
    <col min="2" max="2" width="10" customWidth="1"/>
    <col min="3" max="3" width="22" customWidth="1"/>
    <col min="4" max="4" width="12" customWidth="1"/>
    <col min="5" max="5" width="24" customWidth="1"/>
    <col min="6" max="6" width="16" customWidth="1"/>
    <col min="7" max="7" width="30" customWidth="1"/>
    <col min="8" max="8" width="16" customWidth="1"/>
    <col min="9" max="9" width="30" customWidth="1"/>
    <col min="10" max="10" width="16" customWidth="1"/>
    <col min="11" max="11" width="30" customWidth="1"/>
    <col min="12" max="12" width="12" customWidth="1"/>
    <col min="13" max="15" width="14" customWidth="1"/>
    <col min="16" max="16" width="22" customWidth="1"/>
    <col min="17" max="17" width="28" customWidth="1"/>
    <col min="18" max="32" width="12" hidden="1" customWidth="1"/>
  </cols>
  <sheetData>${rows.join()}</sheetData>
  <autoFilter ref="A1:Q1"/>
  <conditionalFormatting sqref="D2:D$conditionLast">
    <cfRule type="expression" dxfId="0" priority="1">
      <formula>${_escape('D2<0')}</formula>
    </cfRule>
  </conditionalFormatting>
  <pageMargins left="0.7" right="0.7" top="0.75" bottom="0.75" header="0.3" footer="0.3"/>
</worksheet>''';
  }

  static String _headerRow() {
    final List<String> cells = <String>[];
    for (int i = 0; i < headers.length; i++) {
      cells.add(_textCell('${_column(i)}1', headers[i], 1));
    }
    return '<row r="1" spans="1:32">${cells.join()}</row>';
  }

  static String _dataRow(CustomerContact contact, DateTime now, int row) {
    final Map<String, dynamic> note = contact.note;
    final DateTime contactAt =
        _parseDate(note['contactAt']) ?? contact.createdAt;
    final int interval = (note['intervalDays'] as num?)?.toInt() ?? 0;
    final String type = '${note['type'] ?? ''}';
    final String remark = '${note['remark'] ?? ''}';
    final String records1 = _recordsText(note['records']);
    final String records2 = _recordsText(note['records2']);
    final String records3 = _recordsText(note['records3']);
    final double nextSerial = _excelSerial(contactAt) + interval;
    final DateTime nextDate = DateTime(
      contactAt.year,
      contactAt.month,
      contactAt.day,
    ).add(Duration(days: interval));
    final DateTime today = DateTime(now.year, now.month, now.day);
    final int reminderDays = nextDate.difference(today).inDays;

    final List<String> cells = <String>[
      _numberCell('A$row', _excelSerial(contactAt), 2),
      _numberCell('B$row', interval, 3),
      _formulaCell('C$row', 'A$row+B$row', 2, cached: nextSerial),
      _formulaCell(
        'D$row',
        'IF(C$row="","",C$row-TODAY())',
        6,
        cached: reminderDays,
      ),
      _textCell('E$row', contact.name, 4),
      _textCell('F$row', contact.phone, 5),
      _textCell('G$row', records1, 4),
      _textCell('H$row', contact.phone2 ?? '', 5),
      _textCell('I$row', records2, 4),
      _textCell('J$row', '${note['phone3'] ?? ''}', 5),
      _textCell('K$row', records3, 4),
      _textCell('L$row', type, 4),
      _textCell('M$row', '', 4),
      _textCell('N$row', '', 4),
      _textCell('O$row', '', 4),
      _textCell('P$row', contact.updatedAt.toIso8601String(), 4),
      _textCell('Q$row', remark, 4),
      _textCell('R$row', contact.uid, 4),
      _numberCell('S$row', contact.version, 3),
      _textCell('T$row', contact.deletedAt?.toIso8601String() ?? '', 4),
      _textCell('U$row', contact.createdAt.toIso8601String(), 4),
    ];
    return '<row r="$row" spans="1:32">${cells.join()}</row>';
  }

  static String _numberCell(String ref, num value, int style) =>
      '<c r="$ref" s="$style"><v>$value</v></c>';

  static String _formulaCell(
    String ref,
    String formula,
    int style, {
    num? cached,
  }) {
    final String value = cached == null ? '' : '<v>$cached</v>';
    return '<c r="$ref" s="$style"><f>${_escape(formula)}</f>$value</c>';
  }

  static String _textCell(String ref, String value, int style) {
    if (value.isEmpty) return '<c r="$ref" s="$style"/>';
    return '<c r="$ref" s="$style" t="inlineStr">'
        '<is><t xml:space="preserve">${_escape(value)}</t></is></c>';
  }

  static String _column(int index) {
    int value = index + 1;
    String result = '';
    while (value > 0) {
      value--;
      result = String.fromCharCode(65 + value % 26) + result;
      value ~/= 26;
    }
    return result;
  }

  static String _recordsText(dynamic raw) {
    if (raw is! List || raw.isEmpty) return '';
    // 导出固定按时间正序；buildRecordView 会做稳定排序并兼容旧格式。
    final List<PcRecordEntry> entries = buildRecordView(raw);
    final List<String> lines = <String>[];
    for (final PcRecordEntry entry in entries) {
      final String text = '${entry.item['text'] ?? ''}'.trim();
      if (text.isEmpty) continue;
      final DateTime? at = entry.at;
      lines.add(at == null ? text : '${_formatDate(at.toLocal())}：$text');
    }
    return lines.join('\n');
  }

  static String _formatDate(DateTime value) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${value.year}/${two(value.month)}/${two(value.day)}';
  }

  static DateTime? _parseDate(dynamic value) {
    if (value is! String || value.trim().isEmpty) return null;
    return DateTime.tryParse(value.trim());
  }

  static double _excelSerial(DateTime value) {
    // Excel 日期是“墙上时间”，先转本地再按年月日时分秒构造无时区时间。
    final DateTime local = value.toLocal();
    final DateTime wall = DateTime.utc(
      local.year,
      local.month,
      local.day,
      local.hour,
      local.minute,
      local.second,
      local.millisecond,
      local.microsecond,
    );
    return wall.millisecondsSinceEpoch / 86400000 + 25569;
  }

  static String _escape(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');
}
