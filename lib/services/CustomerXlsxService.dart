import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:intl/intl.dart';

import '../constants/AppConstants.dart';
import '../viewmodels/Customer.dart';
import 'ExportChannel.dart';
import 'ImportService.dart';
import 'NumberMeta.dart';

/// 导入表格中的一条跟进记录（at 为空表示导入时取当前时间）
class CustomerDraftRecord {
  const CustomerDraftRecord({required this.text, this.at});

  final String text;
  final DateTime? at;
}

/// 导入表格中的一条客户草稿
class CustomerDraft {
  const CustomerDraft({
    required this.phone,
    required this.label,
    required this.type,
    required this.intervalDays,
    this.name,
    this.plot,
    this.room,
    this.area,
    this.sex,
    this.backupPhone,
    this.remark,
    this.contactAt,
    this.records = const <CustomerDraftRecord>[],
    this.records2 = const <CustomerDraftRecord>[],
  });

  final String phone;
  final String label;
  final String type;
  final int intervalDays;
  final String? name;
  final String? plot;
  final String? room;
  final String? area;

  /// male / female / unknown
  final String? sex;
  final String? backupPhone;
  final String? remark;

  /// 为空时用导入时间
  final DateTime? contactAt;
  final List<CustomerDraftRecord> records;

  /// 电话2 的跟进记录（旧 13 列表格没有此列，按空处理）
  final List<CustomerDraftRecord> records2;
}

/// xlsx 解析结果
class CustomerImportResult {
  const CustomerImportResult({
    required this.drafts,
    required this.perSheet,
    required this.invalidRows,
    required this.invalidSamples,
  });

  final List<CustomerDraft> drafts;

  /// 每个工作表（标签）成功解析的客户数
  final Map<String, int> perSheet;

  /// 缺少/无法识别电话1 而被跳过的行数
  final int invalidRows;

  /// 被跳过行的位置示例（最多 20 条）
  final List<String> invalidSamples;

  int get total => drafts.length;
}

/// 客户资料 xlsx 导入导出服务（纯 Dart，可单测）。
///
/// 模板约定：一个工作表 = 一个客户标签；列顺序可调整，按表头文字映射：
/// A 联络时间 / B 间隔（天） / C 下次联络（导入忽略，导出为 =A+B 公式）/
/// D 姓名 / E 楼盘 / F 房号 / G 性别 / H 面积 / I 电话1 / J 电话2 /
/// K 备注 / L 跟进记录 / M 客户类型（A~E）
class CustomerXlsxService {
  CustomerXlsxService._();

  static const List<String> TEMPLATE_LABELS = <String>[
    '客户',
    '到店',
    '已签',
    '微信',
    '外地',
    '春节',
    '自定义标签1',
    '自定义标签2',
    '自定义标签3',
    '自定义标签4',
  ];

  static const List<String> HEADERS = <String>[
    '联络时间',
    '间隔（天）',
    '下次联络',
    '姓名',
    '楼盘',
    '房号',
    '性别',
    '面积',
    '电话1',
    '电话2',
    '备注',
    '跟进记录',
    '客户类型',
    '电话2跟进记录',
  ];

  static final DateFormat _dateFormat = DateFormat('yyyy/M/d H:mm:ss');

  // ---------------- 导出 ----------------

  /// 生成导出文件字节：按标签分工作表，「客户」永远排第一
  static Uint8List buildBytes(
    List<Customer> customers, {
    List<String> labelOrder = const <String>[],
  }) {
    final Excel excel = Excel.createExcel();
    final List<String> initialSheets =
        excel.tables.keys.toList(growable: false);
    final Map<String, List<Customer>> groups = <String, List<Customer>>{};
    final List<String> order = <String>[];

    void ensure(String label) {
      final String name = _safeSheetName(label);
      if (!groups.containsKey(name)) {
        groups[name] = <Customer>[];
        order.add(name);
      }
    }

    ensure(AppConstants.DEFAULT_LABEL);
    for (final String label in labelOrder) {
      if (label.trim().isNotEmpty) ensure(label.trim());
    }
    for (final Customer customer in customers) {
      ensure(NumberMeta.labelOf(customer));
    }
    for (final Customer customer in customers) {
      groups[_safeSheetName(NumberMeta.labelOf(customer))]!.add(customer);
    }

    for (final String label in order) {
      final Sheet sheet = excel[label];
      sheet.appendRow(
        HEADERS.map<CellValue?>((String h) => TextCellValue(h)).toList(),
      );
      for (final Customer customer in groups[label]!) {
        _appendCustomer(sheet, customer);
      }
    }

    // 删除 createExcel 自带的空白工作表
    for (final String name in initialSheets) {
      if (!order.contains(name) && excel.tables.length > 1) {
        excel.delete(name);
      }
    }
    if (order.isNotEmpty) excel.setDefaultSheet(order.first);

    final List<int>? encoded = excel.encode();
    if (encoded == null) return Uint8List(0);
    return Uint8List.fromList(encoded);
  }

  /// 生成空白模板（10 个工作表 = 10 个标签，仅表头）
  static Uint8List buildTemplateBytes() {
    return buildBytes(const <Customer>[], labelOrder: TEMPLATE_LABELS);
  }

  /// 保存导出文件：Android 走原生 MediaStore 写入「下载/自动拨号」，
  /// 其它平台返回 null（调用方提示暂不支持）。
  static Future<String?> save(Uint8List bytes, String fileName) {
    return ExportChannel.saveXlsx(bytes, fileName);
  }

  static void _appendCustomer(Sheet sheet, Customer customer) {
    final DateTime contactAt = NumberMeta.effectiveContactAtOf(customer);
    final int intervalDays = NumberMeta.intervalDaysOf(customer);
    // append 后的 1-based 行号（公式 A+B 用）
    final int excelRow = sheet.maxRows + 1;
    final String records = NumberMeta.recordsOf(customer)
        .map((FollowRecord e) => '${_dateFormat.format(e.at)}：${e.text}')
        .join('\n');
    final String records2 = NumberMeta.recordsOf(customer, phoneSlot: 2)
        .map((FollowRecord e) => '${_dateFormat.format(e.at)}：${e.text}')
        .join('\n');

    sheet.appendRow(<CellValue?>[
      DateTimeCellValue.fromDateTime(contactAt),
      IntCellValue(intervalDays),
      FormulaCellValue('A$excelRow+B$excelRow'),
      TextCellValue(_nameOf(customer)),
      TextCellValue(NumberMeta.plotOf(customer)),
      TextCellValue(NumberMeta.roomOf(customer)),
      TextCellValue(_sexText(NumberMeta.sexOf(customer))),
      TextCellValue(NumberMeta.areaOf(customer)),
      TextCellValue(customer.phone.trim()),
      TextCellValue(NumberMeta.backupPhoneOf(customer) ?? ''),
      TextCellValue(NumberMeta.remarkOf(customer) ?? ''),
      TextCellValue(records),
      TextCellValue(NumberMeta.typeOf(customer)),
      TextCellValue(records2),
    ]);

    // A 联络时间 / C 下次联络（=A+B 公式）都显示为 yyyy/m/d h:mm:ss
    final CellStyle dateStyle = CellStyle(
      numberFormat: NumFormat.custom(formatCode: 'yyyy/m/d h:mm:ss'),
    );
    for (final int column in <int>[0, 2]) {
      sheet
          .cell(
            CellIndex.indexByColumnRow(
              columnIndex: column,
              rowIndex: excelRow - 1,
            ),
          )
          .cellStyle = dateStyle;
    }
  }

  static String _nameOf(Customer customer) {
    final String name = customer.name.trim();
    if (name.isEmpty || name == customer.phone.trim()) return '';
    return name;
  }

  static String _sexText(String sex) {
    if (sex == AppConstants.SEX_MALE) return AppConstants.SEX_MALE_LABEL;
    if (sex == AppConstants.SEX_FEMALE) return AppConstants.SEX_FEMALE_LABEL;
    return '';
  }

  static String _safeSheetName(String label) {
    final String cleaned =
        label.replaceAll(RegExp(r'[\[\]:\*\?/\\]'), '_').trim();
    final String name = cleaned.isEmpty ? AppConstants.DEFAULT_LABEL : cleaned;
    return name.length > 31 ? name.substring(0, 31) : name;
  }

  // ---------------- 导入 ----------------

  static CustomerImportResult parse(Uint8List bytes) {
    final Excel excel;
    try {
      excel = Excel.decodeBytes(bytes);
    } catch (_) {
      throw const FormatException('不是有效的 xlsx 文件');
    }
    final List<CustomerDraft> drafts = <CustomerDraft>[];
    final Map<String, int> perSheet = <String, int>{};
    final List<String> invalidSamples = <String>[];
    int invalidRows = 0;

    for (final MapEntry<String, Sheet> entry in excel.tables.entries) {
      final String sheetName = entry.key.trim();
      final String label =
          sheetName.isEmpty ? AppConstants.DEFAULT_LABEL : sheetName;
      final List<List<Data?>> rows = entry.value.rows;
      if (rows.isEmpty) continue;

      int headerIndex = -1;
      Map<String, int> columnMap = <String, int>{};
      final int scanLimit = rows.length < 10 ? rows.length : 10;
      for (int i = 0; i < scanLimit; i++) {
        final Map<String, int> candidate = _buildColumnMap(rows[i]);
        if (candidate.containsKey('phone1')) {
          headerIndex = i;
          columnMap = candidate;
          break;
        }
      }
      // 只有表头、没有数据的空工作表直接跳过
      if (headerIndex < 0) continue;

      int count = 0;
      for (int r = headerIndex + 1; r < rows.length; r++) {
        final List<Data?> row = rows[r];
        if (_rowEmpty(row)) continue;
        final CustomerDraft? draft = _parseRow(row, columnMap, label);
        if (draft == null) {
          invalidRows++;
          if (invalidSamples.length < 20) {
            invalidSamples.add('$label 第${r + 1}行');
          }
          continue;
        }
        drafts.add(draft);
        count++;
      }
      if (count > 0) perSheet[label] = count;
    }

    return CustomerImportResult(
      drafts: drafts,
      perSheet: perSheet,
      invalidRows: invalidRows,
      invalidSamples: invalidSamples,
    );
  }

  static Map<String, int> _buildColumnMap(List<Data?> row) {
    final Map<String, int> map = <String, int>{};
    for (int i = 0; i < row.length; i++) {
      final String header = _cellText(row[i]).replaceAll(RegExp(r'\s'), '');
      final String? key = _canonicalHeader(header);
      if (key != null) map.putIfAbsent(key, () => i);
    }
    return map;
  }

  static String? _canonicalHeader(String header) {
    if (header.isEmpty) return null;
    switch (header) {
      case '联络时间':
      case '联系时间':
      case '最近联系':
      case '电话联系时间':
        return 'contactAt';
      case '间隔（天）':
      case '间隔(天)':
      case '间隔':
      case '间隔天数':
        return 'interval';
      case '下次联络':
      case '下次联系':
        return 'next';
      case '姓名':
      case '名字':
      case '联系人':
      case '客户姓名':
        return 'name';
      case '楼盘':
      case '项目':
      case '小区':
        return 'plot';
      case '房号':
      case '门牌号':
        return 'room';
      case '性别':
        return 'sex';
      case '面积':
        return 'area';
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
        return 'records';
      case '电话2跟进记录':
      case '电话2记录':
        return 'records2';
      case '客户类型':
      case '类型':
        return 'type';
      default:
        return null;
    }
  }

  static CustomerDraft? _parseRow(
    List<Data?> row,
    Map<String, int> columnMap,
    String label,
  ) {
    Data? cell(String key) {
      final int? index = columnMap[key];
      if (index == null || index >= row.length) return null;
      return row[index];
    }

    final String? phone = ImportService.normalizePhone(
      _cellText(cell('phone1')),
      allowLandline: true,
    );
    if (phone == null) return null;

    final String? backupPhone = ImportService.normalizePhone(
      _cellText(cell('phone2')),
      allowLandline: true,
    );

    final DateTime? contactAt = _cellDateTime(cell('contactAt'));
    final String typeText = _cellText(cell('type'));

    return CustomerDraft(
      phone: phone,
      label: label,
      type: AppConstants.normalizeCustomerType(typeText),
      intervalDays: _cellInt(cell('interval')),
      name: _nullableText(_cellText(cell('name'))),
      plot: _nullableText(_cellText(cell('plot'))),
      room: _nullableText(_cellText(cell('room'))),
      area: _nullableText(_cellText(cell('area'))),
      sex: _sexValue(_cellText(cell('sex'))),
      backupPhone: backupPhone,
      remark: _nullableText(_cellText(cell('remark'))),
      contactAt: contactAt,
      records: _parseRecords(_cellText(cell('records'))),
      records2: _parseRecords(_cellText(cell('records2'))),
    );
  }

  static bool _rowEmpty(List<Data?> row) {
    for (final Data? cell in row) {
      if (_cellText(cell).trim().isNotEmpty) return false;
    }
    return true;
  }

  static String? _nullableText(String value) {
    final String text = value.trim();
    return text.isEmpty ? null : text;
  }

  static String? _sexValue(String text) {
    final String value = text.trim();
    if (value == '男' || value.toUpperCase() == 'M' || value == 'male') {
      return AppConstants.SEX_MALE;
    }
    if (value == '女' || value.toUpperCase() == 'F' || value == 'female') {
      return AppConstants.SEX_FEMALE;
    }
    return null;
  }

  // ---------------- 单元格读取 ----------------

  static String _cellText(Data? data) {
    final CellValue? value = data?.value;
    if (value == null) return '';
    if (value is TextCellValue) return value.value.toString().trim();
    if (value is FormulaCellValue) return value.formula.trim();
    if (value is IntCellValue) return value.value.toString();
    if (value is DoubleCellValue) return _numberText(value.value);
    if (value is BoolCellValue) return value.value ? '是' : '否';
    if (value is DateCellValue) {
      return _dateFormat.format(value.asDateTimeLocal());
    }
    if (value is DateTimeCellValue) {
      return _dateFormat.format(value.asDateTimeLocal());
    }
    if (value is TimeCellValue) return value.toString();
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
    return _parseDateTimeText(_cellText(data));
  }

  static DateTime _fromExcelSerial(num serial) {
    // Excel 1900 日期系统：以 1899-12-30 为基准，可直接叠加小数天
    final int micros = (serial * Duration.microsecondsPerDay).round();
    return DateTime(1899, 12, 30).add(Duration(microseconds: micros));
  }

  static DateTime? _parseDateTimeText(String input) {
    String text = input.trim();
    if (text.isEmpty) return null;

    final DateTime? direct = DateTime.tryParse(text);
    if (direct != null) return direct;

    final double? serial = double.tryParse(text);
    if (serial != null) return _fromExcelSerial(serial);

    // 中文日期：2026年12月8日 17:57:49
    text = text
        .replaceAll('年', '/')
        .replaceAll('月', '/')
        .replaceAll('日', ' ')
        .replaceAll('时', ':')
        .replaceAll('点', ':')
        .replaceAll('分', ':')
        .replaceAll('秒', '')
        .trim();
    final RegExp re = RegExp(
      r'^(\d{4})[/\-.](\d{1,2})[/\-.](\d{1,2})'
      r'(?:[ T]+(\d{1,2}):(\d{1,2})(?::(\d{1,2}))?)?$',
    );
    final RegExpMatch? match = re.firstMatch(text);
    if (match == null) return null;
    final int year = int.parse(match.group(1)!);
    final int month = int.parse(match.group(2)!);
    final int day = int.parse(match.group(3)!);
    final int hour = match.group(4) == null ? 0 : int.parse(match.group(4)!);
    final int minute = match.group(5) == null ? 0 : int.parse(match.group(5)!);
    final int second = match.group(6) == null ? 0 : int.parse(match.group(6)!);
    return DateTime(year, month, day, hour, minute, second);
  }

  // ---------------- 跟进记录 / 落库 ----------------

  static List<CustomerDraftRecord> _parseRecords(String input) {
    final List<CustomerDraftRecord> records = <CustomerDraftRecord>[];
    for (final String line in input.split(RegExp(r'\r\n|\r|\n'))) {
      final String text = line.trim();
      if (text.isEmpty) continue;
      final (DateTime, String)? parsed = _splitRecordLine(text);
      if (parsed == null) {
        records.add(CustomerDraftRecord(text: text));
      } else if (parsed.$2.isNotEmpty) {
        records.add(CustomerDraftRecord(at: parsed.$1, text: parsed.$2));
      }
    }
    records.sort((CustomerDraftRecord a, CustomerDraftRecord b) {
      final DateTime da = a.at ?? DateTime.fromMillisecondsSinceEpoch(0);
      final DateTime db = b.at ?? DateTime.fromMillisecondsSinceEpoch(0);
      return da.compareTo(db);
    });
    return records;
  }

  /// 拆出「yyyy/M/d H:mm:ss：内容」里的时间与内容
  static (DateTime, String)? _splitRecordLine(String line) {
    final RegExp re = RegExp(
      r'^\s*(\d{4}[/\-.]\d{1,2}[/\-.]\d{1,2})'
      r'(?:[ T]+(\d{1,2}:\d{1,2}(?::\d{1,2})?))?'
      r'\s*[：:]?\s*(.*)$',
    );
    final RegExpMatch? match = re.firstMatch(line);
    if (match == null) return null;
    final String datePart = match.group(1)!;
    final String? timePart = match.group(2);
    final String rest = (match.group(3) ?? '').trim();
    final DateTime? at =
        _parseDateTimeText(timePart == null ? datePart : '$datePart $timePart');
    if (at == null) return null;
    return (at, rest);
  }

  /// 草稿 → Customer（导入时落库）。contactAt 为空取 fallbackNow。
  static Customer toCustomer(CustomerDraft draft, DateTime fallbackNow) {
    final DateTime contactAt = draft.contactAt ?? fallbackNow;
    final Map<String, dynamic> extra = <String, dynamic>{
      'type': draft.type,
      'contactAt': contactAt.toIso8601String(),
      'intervalDays': draft.intervalDays,
    };
    if (draft.plot != null) extra['plot'] = draft.plot;
    if (draft.room != null) extra['room'] = draft.room;
    if (draft.area != null) extra['area'] = draft.area;
    if (draft.sex != null) extra['sex'] = draft.sex;
    if (draft.backupPhone != null) extra['backupPhone'] = draft.backupPhone;
    if (draft.remark != null) extra['remark'] = draft.remark;
    if (draft.records.isNotEmpty) {
      extra['records'] = draft.records
          .map(
            (CustomerDraftRecord e) => FollowRecord(
              at: e.at ?? fallbackNow,
              text: e.text,
            ).toJson(),
          )
          .toList();
    }
    if (draft.records2.isNotEmpty) {
      extra['records2'] = draft.records2
          .map(
            (CustomerDraftRecord e) => FollowRecord(
              at: e.at ?? fallbackNow,
              text: e.text,
            ).toJson(),
          )
          .toList();
    }

    final String name = (draft.name ?? '').trim();
    return Customer()
      ..name = name.isEmpty ? draft.phone : name
      ..phone = draft.phone
      ..tag = draft.label
      ..rating = 1
      ..createdAt = fallbackNow
      ..note = jsonEncode(extra);
  }
}
