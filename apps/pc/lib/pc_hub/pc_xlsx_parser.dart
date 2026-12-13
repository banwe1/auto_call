import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:excel/excel.dart';

/// 读取固定模板：优先按表头名定位列；没有表头时按导出模板的固定列顺序解析。
/// R–U 隐藏列保存同步元数据；旧模板（类型在 M、标签在 N）仍能按表头名解析。
class PcXlsxParser {
  PcXlsxParser._();

  /// 解析固定模板；不给 [sheetName] 时合并工作簿内所有工作表。
  ///
  /// 手机端按标签分表导出（一个工作表 = 一个标签），这里逐表解析，
  /// 无「标签」列时用工作表名推断标签，保证与 PC 端标签一致。
  static List<CustomerContact> parse(Uint8List bytes, {String? sheetName}) {
    final Excel excel;
    try {
      excel = Excel.decodeBytes(_normalizeStyles(bytes));
    } catch (_) {
      throw const FormatException('不是有效的 xlsx 文件');
    }
    if (excel.tables.isEmpty) return <CustomerContact>[];
    final Map<String, Sheet> tables = excel.tables;
    final Iterable<MapEntry<String, Sheet>> entries =
        sheetName != null && tables.containsKey(sheetName)
        ? <MapEntry<String, Sheet>>[
            MapEntry<String, Sheet>(sheetName, tables[sheetName]!),
          ]
        : tables.entries;
    final List<CustomerContact> result = <CustomerContact>[];
    for (final MapEntry<String, Sheet> entry in entries) {
      result.addAll(_parseSheet(entry.value, entry.key));
    }
    return result;
  }

  /// WPS / 部分 Excel 版本会把 41–44 等本地化内置数字格式写进
  /// `<numFmts>`；`excel` 4.0.6 要求自定义格式编号必须 ≥164，否则直接抛异常。
  /// 这里仅在内存中把这类编号重排到 164 以上，不改变用户文件。
  static Uint8List _normalizeStyles(Uint8List bytes) {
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
      // 兼容处理失败时退回原始字节，由 decodeBytes 决定是否视为非法文件。
      return bytes;
    }
  }

  static List<CustomerContact> _parseSheet(Sheet sheet, String name) {
    final List<List<Data?>> rows = sheet.rows;
    if (rows.isEmpty) return <CustomerContact>[];
    final int headerIndex = _findHeader(rows);
    // 无表头时按固定模板列顺序解析：数据从第一行开始，列位置与导出模板一致。
    final Map<String, int> columns = headerIndex >= 0
        ? _headerMap(rows[headerIndex])
        : _templateColumnMap;
    final int dataStart = headerIndex >= 0 ? headerIndex + 1 : 0;
    final bool hasTagColumn = columns.containsKey('tag');
    final String inferred = _sheetName(name);
    final List<CustomerContact> result = <CustomerContact>[];
    for (int r = dataStart; r < rows.length; r++) {
      final List<Data?> row = rows[r];
      if (_rowEmpty(row)) continue;
      final CustomerContact? contact = _parseRow(row, columns);
      if (contact == null) continue;
      if (!hasTagColumn && contact.tag.trim().isEmpty) {
        result.add(contact.copyWith(tag: inferred));
        continue;
      }
      result.add(contact);
    }
    return result;
  }

  /// Excel 工作表名：去掉非法字符，最长 31 字符；空标签回退「客户」。
  static String _sheetName(String raw) {
    String name = raw.trim().replaceAll(RegExp(r'[:\\/?*\[\]]'), ' ').trim();
    if (name.isEmpty) name = '客户';
    if (name.length > 31) name = name.substring(0, 31);
    return name;
  }

  static int _findHeader(List<List<Data?>> rows) {
    final int scanLimit = rows.length < 10 ? rows.length : 10;
    for (int i = 0; i < scanLimit; i++) {
      final Map<String, int> columns = _headerMap(rows[i]);
      if (columns.containsKey('phone1') && columns.containsKey('name')) {
        return i;
      }
    }
    return -1;
  }

  static Map<String, int> _headerMap(List<Data?> row) {
    final Map<String, int> result = <String, int>{};
    for (int i = 0; i < row.length; i++) {
      final String? key = _canonicalHeader(_cellText(row[i]));
      if (key != null) result.putIfAbsent(key, () => i);
    }
    return result;
  }

  /// 无表头时使用的固定模板列顺序，必须与 [PcXlsxSheet.headers] 保持一致。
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
      case '电话3':
        return 'phone3';
      case '电话3跟进记录':
      case '电话3记录':
        return 'records3';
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

  static CustomerContact? _parseRow(List<Data?> row, Map<String, int> columns) {
    Data? cell(String key) {
      final int? index = columns[key];
      if (index == null || index >= row.length) return null;
      return row[index];
    }

    final String phone = _cellText(cell('phone1')).trim();
    if (phone.isEmpty) return null;
    final String name = _cellText(cell('name')).trim();
    final String? phone2 = _nullable(_cellText(cell('phone2')));
    final DateTime? contactAt = _cellDateTime(cell('contactAt'));
    final DateTime? createdAt = _cellDateTime(cell('createdAt'));
    final DateTime? deletedAt = _cellDateTime(cell('deletedAt'));
    final DateTime fallback = createdAt ?? contactAt ?? DateTime.now();
    final DateTime updatedAt = _cellDateTime(cell('updatedAt')) ?? fallback;
    final String uid = ContactUid.ensure(_cellText(cell('uid')));
    final int version = _cellInt(cell('version'));
    final String type = _cellText(cell('type')).trim();
    final String remark = _cellText(cell('remark')).trim();
    final List<Map<String, dynamic>> records = _parseRecords(
      _cellText(cell('records')),
    );
    final List<Map<String, dynamic>> records2 = _parseRecords(
      _cellText(cell('records2')),
    );
    final List<Map<String, dynamic>> records3 = _parseRecords(
      _cellText(cell('records3')),
    );
    final String phone3 = _cellText(cell('phone3')).trim();

    final Map<String, dynamic> note = <String, dynamic>{
      'uid': uid,
      if (contactAt != null) 'contactAt': contactAt.toIso8601String(),
      'intervalDays': _cellInt(cell('interval')),
      if (type.isNotEmpty) 'type': type,
      if (remark.isNotEmpty) 'remark': remark,
      if (records.isNotEmpty) 'records': records,
      if (records2.isNotEmpty) 'records2': records2,
      if (records3.isNotEmpty) 'records3': records3,
      if (phone3.isNotEmpty) 'phone3': phone3,
      if (deletedAt != null) 'deletedAt': deletedAt.toIso8601String(),
    };

    return CustomerContact(
      uid: uid,
      name: name.isEmpty ? phone : name,
      phone: phone,
      phone2: phone2,
      tag: _cellText(cell('tag')).trim(),
      rating: 1,
      createdAt: fallback,
      note: note,
      version: version <= 0 ? 1 : version,
      updatedAt: updatedAt,
      deletedAt: deletedAt,
    );
  }

  static bool _rowEmpty(List<Data?> row) {
    for (final Data? cell in row) {
      if (_cellText(cell).trim().isNotEmpty) return false;
    }
    return true;
  }

  static String? _nullable(String value) {
    final String text = value.trim();
    return text.isEmpty ? null : text;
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

  static int _cellInt(Data? data) {
    final CellValue? value = data?.value;
    if (value is IntCellValue) return value.value;
    if (value is DoubleCellValue) return value.value.toInt();
    final String text = _cellText(data).replaceAll(RegExp(r'[^0-9\-]'), '');
    return int.tryParse(text) ?? 0;
  }

  static DateTime? _cellDateTime(Data? data) {
    final CellValue? value = data?.value;
    if (value is DateTimeCellValue) return value.asDateTimeLocal();
    if (value is DateCellValue) return value.asDateTimeLocal();
    if (value is IntCellValue) return _fromExcelSerial(value.value);
    if (value is DoubleCellValue) return _fromExcelSerial(value.value);
    if (value == null) return null;
    final String text = _cellText(data).trim();
    if (text.isEmpty) return null;
    final DateTime? direct = DateTime.tryParse(text);
    if (direct != null) return direct;
    final double? serial = double.tryParse(text);
    if (serial != null) return _fromExcelSerial(serial);
    return null;
  }

  static DateTime _fromExcelSerial(num serial) {
    final int micros = (serial * Duration.microsecondsPerDay).round();
    return DateTime(1899, 12, 30).add(Duration(microseconds: micros));
  }

  static List<Map<String, dynamic>> _parseRecords(String input) {
    final List<Map<String, dynamic>> result = <Map<String, dynamic>>[];
    // 兼容导出格式 `yyyy/M/d：内容` 与旧格式 `yyyy/M/d H:mm:ss：内容`。
    final RegExp pattern = RegExp(
      r'^(\d{4})/(\d{1,2})/(\d{1,2})(?:\s+(\d{1,2}):(\d{1,2})(?::(\d{1,2}))?)?[：:]\s*(.*)$',
    );
    for (final String line in input.split(RegExp(r'\r\n|\r|\n'))) {
      final String text = line.trim();
      if (text.isEmpty) continue;
      final RegExpMatch? match = pattern.firstMatch(text);
      if (match == null) {
        result.add(<String, dynamic>{'text': text});
        continue;
      }
      final DateTime at = DateTime(
        int.parse(match.group(1)!),
        int.parse(match.group(2)!),
        int.parse(match.group(3)!),
        int.tryParse(match.group(4) ?? '') ?? 0,
        int.tryParse(match.group(5) ?? '') ?? 0,
        int.tryParse(match.group(6) ?? '') ?? 0,
      );
      final String content = match.group(7)!.trim();
      if (content.isNotEmpty) {
        result.add(<String, dynamic>{
          'at': at.toIso8601String(),
          'text': content,
        });
      }
    }
    return result;
  }
}
