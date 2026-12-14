import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:excel/excel.dart';

import 'pc_call_log_parser.dart';
import 'pc_csv_reader.dart';
import 'pc_date_parser.dart';
import 'pc_followup_parser.dart';
import 'pc_import_models.dart';
import 'pc_phone_normalizer.dart';

/// PC 端 Excel/CSV 统一导入编排器（§16.4.3 导入规则与容错）。
///
/// 只服务 PC 端（导入只在电脑端做）。与旧 `PcXlsxParser` 并存、互不影响：
/// 旧 parser 供既有往返/无表头测试与兼容调用，本编排器负责带容错与报告的新导入。
class PcContactImporter {
  PcContactImporter._();

  /// 导入入口：按文件名/字节头判断 xlsx 或 csv，解析为联系人并汇总报告。
  static PcContactImportResult importBytes(
    Uint8List bytes, {
    String? fileName,
  }) {
    if (_isCsv(bytes, fileName)) {
      final String text = _decodeText(bytes);
      final List<List<String>> rows = PcCsvReader.parse(text);
      return _importSheets(<_SheetTable>[
        _SheetTable(name: _baseName(fileName), rows: rows),
      ]);
    }

    final Excel excel;
    try {
      excel = Excel.decodeBytes(_normalizeWpsStyles(bytes));
    } catch (_) {
      throw const FormatException('不是有效的 xlsx 文件');
    }
    final List<_SheetTable> sheets = <_SheetTable>[];
    excel.tables.forEach((String name, Sheet sheet) {
      final List<List<String>> rows = sheet.rows
          .map((List<Data?> row) => row.map(_cellText).toList())
          .toList();
      sheets.add(_SheetTable(name: name, rows: rows));
    });
    return _importSheets(sheets);
  }

  static bool _isCsv(Uint8List bytes, String? fileName) {
    final String n = (fileName ?? '').toLowerCase();
    if (n.endsWith('.xlsx') || n.endsWith('.xlsm')) return false;
    if (n.endsWith('.csv') || n.endsWith('.txt')) return true;
    // 无扩展名：xlsx 是 zip（首字节 'PK'）；否则当作文本 CSV。
    return !(bytes.length >= 2 && bytes[0] == 0x50 && bytes[1] == 0x4B);
  }

  static String _decodeText(Uint8List bytes) {
    try {
      return utf8.decode(bytes);
    } catch (_) {
      return utf8.decode(bytes, allowMalformed: true);
    }
  }

  static String _baseName(String? path) {
    if (path == null || path.trim().isEmpty) return '导入';
    final String base = path.split(RegExp(r'[\\/]')).last;
    final int dot = base.lastIndexOf('.');
    return _sheetName(dot > 0 ? base.substring(0, dot) : base);
  }

  /// 工作表/标签名净化：去非法字符，最长 31；空则「客户」。
  static String _sheetName(String raw) {
    String name = raw.trim().replaceAll(RegExp(r'[:\\/?*\[\]]'), ' ').trim();
    if (name.isEmpty) name = '客户';
    if (name.length > 31) name = name.substring(0, 31);
    return name;
  }

  static PcContactImportResult _importSheets(
    List<_SheetTable> sheets, {
    String? sheetName,
  }) {
    final List<CustomerContact> contacts = <CustomerContact>[];
    final List<PcSkippedRow> skipped = <PcSkippedRow>[];
    final Map<String, int> perSheet = <String, int>{};
    int valid = 0;
    int autoYear = 0;
    int unparsed = 0;
    int invalidCall = 0;
    final Iterable<_SheetTable> chosen =
        (sheetName != null &&
            sheets.any((_SheetTable s) => s.name == sheetName))
        ? sheets.where((_SheetTable s) => s.name == sheetName)
        : sheets;
    for (final _SheetTable sheet in chosen) {
      if (sheet.rows.isEmpty) continue;
      final int headerIndex = _findHeader(sheet.rows);
      final Map<String, int> columns = headerIndex >= 0
          ? _headerMap(sheet.rows[headerIndex])
          : _templateColumnMap;
      final bool hasTag = columns.containsKey('tag');
      final String inferred = _sheetName(sheet.name);
      final int dataStart = headerIndex >= 0 ? headerIndex + 1 : 0;
      int sheetValid = 0;
      for (int r = dataStart; r < sheet.rows.length; r++) {
        final List<String> row = sheet.rows[r];
        if (_rowEmpty(row)) continue;
        try {
          final _Built b = _buildRow(row, columns);
          if (b.contact == null) {
            skipped.add(
              PcSkippedRow(
                sheet: sheet.name,
                row: r + 1,
                reason: b.reason ?? '无法解析',
              ),
            );
            continue;
          }
          autoYear += b.autoYear;
          unparsed += b.unparsedRec;
          invalidCall += b.invalidCall;
          CustomerContact c = b.contact!;
          if (!hasTag && c.tag.trim().isEmpty) {
            c = c.copyWith(tag: inferred);
          }
          contacts.add(c);
          valid++;
          sheetValid++;
        } catch (e) {
          skipped.add(
            PcSkippedRow(sheet: sheet.name, row: r + 1, reason: '$e'),
          );
        }
      }
      perSheet[sheet.name] = sheetValid;
    }
    return PcContactImportResult(
      contacts: contacts,
      validCount: valid,
      skippedCount: skipped.length,
      skippedDetails: skipped.length > 20 ? skipped.sublist(0, 20) : skipped,
      autoFilledYearCount: autoYear,
      unparsedRecordLines: unparsed,
      invalidCallLogCount: invalidCall,
      perSheet: perSheet,
    );
  }

  static _Built _buildRow(List<String> row, Map<String, int> columns) {
    final String rawPhone = _at(row, columns, 'phone1').trim();
    final String? phone = PcPhoneNormalizer.normalize(rawPhone);
    if (phone == null) {
      return _Built(
        contact: null,
        reason: rawPhone.isEmpty ? '电话1 为空' : '电话1 非法：$rawPhone',
      );
    }

    String? phone2 = PcPhoneNormalizer.normalize(_at(row, columns, 'phone2'));
    if (phone2 == phone) phone2 = null;
    String? phone3 = PcPhoneNormalizer.normalize(_at(row, columns, 'phone3'));
    if (phone3 == phone || phone3 == phone2) phone3 = null;

    final DateTime now = DateTime.now();
    final DateTime? contactAt = PcDateParser.parse(
      _at(row, columns, 'contactAt'),
    );
    final DateTime? createdAt = PcDateParser.parse(
      _at(row, columns, 'createdAt'),
    );
    final DateTime? deletedAt = PcDateParser.parse(
      _at(row, columns, 'deletedAt'),
    );
    final DateTime fallback = createdAt ?? contactAt ?? now;
    final DateTime updatedAt =
        PcDateParser.parse(_at(row, columns, 'updatedAt')) ?? fallback;

    final String name = _at(row, columns, 'name').trim();
    final String uid = ContactUid.ensure(_at(row, columns, 'uid'));
    final int version = _toInt(_at(row, columns, 'version'));
    final String type = _at(row, columns, 'type').trim();
    final String remark = _at(row, columns, 'remark').trim();

    final DateTime recBase = contactAt ?? createdAt ?? now;
    final PcFollowUpParseResult r1 = PcFollowUpParser.parse(
      _at(row, columns, 'records'),
      baseDate: recBase,
    );
    final PcFollowUpParseResult r2 = PcFollowUpParser.parse(
      _at(row, columns, 'records2'),
      baseDate: recBase,
    );
    final PcFollowUpParseResult r3 = PcFollowUpParser.parse(
      _at(row, columns, 'records3'),
      baseDate: recBase,
    );

    int invalidCall = 0;
    final Map<String, List<Map<String, dynamic>>> callLogs =
        <String, List<Map<String, dynamic>>>{};
    for (final String key in <String>['callLog1', 'callLog2', 'callLog3']) {
      final String raw = _at(row, columns, key);
      if (raw.trim().isEmpty) continue;
      final List<PcCallLogLine> parsed = PcCallLogParser.parseBlock(raw);
      final int total = raw
          .split(RegExp(r'\r\n|\r|\n'))
          .where((String e) => e.trim().isNotEmpty)
          .length;
      final int bad = total - parsed.length;
      if (bad > 0) invalidCall += bad;
      if (parsed.isNotEmpty) {
        callLogs[key] = parsed
            .map(
              (PcCallLogLine e) => <String, dynamic>{
                'dialedAt': e.dialedAt.toIso8601String(),
                'durationSec': e.durationSec,
                'connected': e.connected,
              },
            )
            .toList();
      }
    }

    final Map<String, dynamic> note = <String, dynamic>{
      'uid': uid,
      if (contactAt != null) 'contactAt': contactAt.toIso8601String(),
      'intervalDays': _toInt(_at(row, columns, 'interval')),
      if (type.isNotEmpty) 'type': type,
      if (remark.isNotEmpty) 'remark': remark,
      if (r1.records.isNotEmpty) 'records': r1.records,
      if (r2.records.isNotEmpty) 'records2': r2.records,
      if (r3.records.isNotEmpty) 'records3': r3.records,
      if (deletedAt != null) 'deletedAt': deletedAt.toIso8601String(),
      ...callLogs,
    };
    for (int i = 1; i <= 3; i++) {
      final String extra = _at(row, columns, 'extra$i').trim();
      if (extra.isNotEmpty) note['extra$i'] = extra;
    }
    if (phone3 != null) note['phone3'] = phone3;

    final CustomerContact contact = CustomerContact(
      uid: uid,
      name: name.isEmpty ? phone : name,
      phone: phone,
      phone2: phone2,
      tag: _at(row, columns, 'tag').trim(),
      rating: 1,
      createdAt: fallback,
      note: note,
      version: version <= 0 ? 1 : version,
      updatedAt: updatedAt,
      deletedAt: deletedAt,
    );
    return _Built(
      contact: contact,
      autoYear:
          r1.autoFilledYearCount +
          r2.autoFilledYearCount +
          r3.autoFilledYearCount,
      unparsedRec:
          r1.unparsedLineCount + r2.unparsedLineCount + r3.unparsedLineCount,
      invalidCall: invalidCall,
    );
  }

  static String _at(List<String> row, Map<String, int> columns, String key) {
    final int? index = columns[key];
    if (index == null || index >= row.length) return '';
    return row[index];
  }

  static int _toInt(String input) {
    final String digits = input.replaceAll(RegExp(r'[^0-9\-]'), '');
    return int.tryParse(digits) ?? 0;
  }

  static bool _rowEmpty(List<String> row) {
    for (final String cell in row) {
      if (cell.trim().isNotEmpty) return false;
    }
    return true;
  }

  static int _findHeader(List<List<String>> rows) {
    final int limit = rows.length < 10 ? rows.length : 10;
    for (int i = 0; i < limit; i++) {
      final Map<String, int> columns = _headerMap(rows[i]);
      if (columns.containsKey('phone1') && columns.containsKey('name')) {
        return i;
      }
    }
    return -1;
  }

  static Map<String, int> _headerMap(List<String> row) {
    final Map<String, int> result = <String, int>{};
    for (int i = 0; i < row.length; i++) {
      final String? key = _canonicalHeader(row[i]);
      if (key != null) result.putIfAbsent(key, () => i);
    }
    return result;
  }

  /// 无表头时按导出模板固定列顺序（A–U），下标与 `PcXlsxSheet.headers` 一致。
  static const Map<String, int> _templateColumnMap = <String, int>{
    'contactAt': 0,
    'interval': 1,
    'name': 4,
    'phone1': 5,
    'records': 6,
    'phone2': 7,
    'records2': 8,
    'phone3': 9,
    'records3': 10,
    'type': 11,
    'updatedAt': 15,
    'remark': 16,
    'uid': 17,
    'version': 18,
    'deletedAt': 19,
    'createdAt': 20,
  };

  static String? _canonicalHeader(String input) {
    final String header = input.replaceAll(RegExp(r'\s'), '');
    if (header.isEmpty) return null;
    switch (header) {
      case '联系时间':
      case '联络时间':
      case '最近联系':
      case '电话联系时间':
        return 'contactAt';
      case '间隔（天）':
      case '间隔(天)':
      case '间隔':
      case '间隔天数':
        return 'interval';
      case '姓名':
      case '名字':
      case '联系人':
      case '客户姓名':
        return 'name';
      case '电话1':
      case '电话':
      case '手机号':
      case '手机':
      case '联系电话':
      case '电话号码':
        return 'phone1';
      case '电话2':
      case '备用号码':
      case '备用电话':
      case '更多电话':
        return 'phone2';
      case '电话3':
        return 'phone3';
      case '备注':
      case '说明':
        return 'remark';
      case '跟进记录':
      case '跟进':
      case '记录':
      case '电话1跟进记录':
      case '电话1记录':
        return 'records';
      case '电话2跟进记录':
      case '电话2记录':
        return 'records2';
      case '电话3跟进记录':
      case '电话3记录':
        return 'records3';
      case '电话1通话记录':
      case '电话1通话':
      case '通话记录1':
        return 'callLog1';
      case '电话2通话记录':
      case '电话2通话':
      case '通话记录2':
        return 'callLog2';
      case '电话3通话记录':
      case '电话3通话':
      case '通话记录3':
        return 'callLog3';
      case '其他信息①':
      case '其他信息1':
        return 'extra1';
      case '其他信息②':
      case '其他信息2':
        return 'extra2';
      case '其他信息③':
      case '其他信息3':
        return 'extra3';
      case '客户类型':
      case '类型':
        return 'type';
      case '标签':
        return 'tag';
      case 'UID':
        return 'uid';
      case '版本':
        return 'version';
      case '更新时间':
        return 'updatedAt';
      case '删除时间':
        return 'deletedAt';
      case '创建时间':
        return 'createdAt';
      default:
        return null;
    }
  }

  static String _cellText(Data? data) {
    final CellValue? value = data?.value;
    if (value == null) return '';
    if (value is TextCellValue) return value.value.toString().trim();
    if (value is FormulaCellValue) return value.formula.trim();
    if (value is IntCellValue) return value.value.toString();
    if (value is DoubleCellValue) return _numberText(value.value);
    if (value is BoolCellValue) return value.value ? '是' : '否';
    if (value is DateCellValue) {
      return value.asDateTimeLocal().toIso8601String();
    }
    if (value is DateTimeCellValue) {
      return value.asDateTimeLocal().toIso8601String();
    }
    return value.toString();
  }

  static String _numberText(double value) {
    if (value == value.roundToDouble() && value.abs() < 1e15) {
      return value.toInt().toString();
    }
    return value.toString();
  }

  /// WPS / 部分 Excel 会把 41–44 等本地化内置数字格式写进 `<numFmts>`；
  /// `excel` 4.0.6 要求自定义格式编号 ≥164，否则解码抛异常。这里仅在内存中
  /// 把这类编号重排到 164 以上，不改用户文件（与 `PcXlsxParser` 同实现）。
  static Uint8List _normalizeWpsStyles(Uint8List bytes) {
    try {
      final Archive archive = ZipDecoder().decodeBytes(bytes);
      final ArchiveFile? styles = archive.findFile('xl/styles.xml');
      if (styles == null) return bytes;
      String xml = utf8.decode(styles.content as List<int>);
      final RegExp numFmtsBlock = RegExp(
        r'<numFmts\b[^>]*>([\s\S]*?)</numFmts>',
      );
      final RegExpMatch? numFmts = numFmtsBlock.firstMatch(xml);
      if (numFmts == null) return bytes;
      final RegExp definition = RegExp(
        r'<numFmt\b[^>]*\bnumFmtId="(\d+)"[^>]*>',
      );
      final RegExp idAttribute = RegExp(r'numFmtId="(\d+)"');
      final Set<int> used = <int>{
        for (final Match match in idAttribute.allMatches(xml))
          int.parse(match.group(1)!),
      };
      int next = 164;
      final Map<int, int> remap = <int, int>{};
      for (final Match match in definition.allMatches(numFmts.group(1)!)) {
        final int id = int.parse(match.group(1)!);
        if (id >= 164 || remap.containsKey(id)) continue;
        while (used.contains(next)) {
          next++;
        }
        remap[id] = next;
        used.add(next);
      }
      if (remap.isEmpty) return bytes;
      xml = xml.replaceAllMapped(idAttribute, (Match match) {
        final int? target = remap[int.parse(match.group(1)!)];
        return 'numFmtId="${target ?? match.group(1)}"';
      });
      final Archive out = Archive();
      for (final ArchiveFile file in archive.files) {
        if (file.name == 'xl/styles.xml') continue;
        out.addFile(ArchiveFile(file.name, file.size, file.content));
      }
      final List<int> encoded = utf8.encode(xml);
      out.addFile(ArchiveFile('xl/styles.xml', encoded.length, encoded));
      final List<int>? zipped = ZipEncoder().encode(out);
      return zipped == null ? bytes : Uint8List.fromList(zipped);
    } catch (_) {
      return bytes;
    }
  }
}

/// 内部：一张工作表的纯文本视图（行 × 单元格文本）。
class _SheetTable {
  _SheetTable({required this.name, required this.rows});
  final String name;
  final List<List<String>> rows;
}

/// 内部：单行构建结果（`contact` 为空表示跳过并带 `reason`）。
class _Built {
  _Built({
    required this.contact,
    this.reason,
    this.autoYear = 0,
    this.unparsedRec = 0,
    this.invalidCall = 0,
  });
  final CustomerContact? contact;
  final String? reason;
  final int autoYear;
  final int unparsedRec;
  final int invalidCall;
}
