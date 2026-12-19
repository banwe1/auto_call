import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/table/contact_records_view_model.dart';
import 'package:trina_grid/trina_grid.dart';

/// 表格列字段名（与 [TrinaRow.cells] 的 key 对应）。
class ContactGridFields {
  ContactGridFields._();

  static const String name = 'name';
  static const String phone = 'phone';
  static const String phone2 = 'phone2';
  static const String type = 'type';
  static const String tag = 'tag';
  static const String remark = 'remark';
  static const String contactAt = 'contactAt';
  static const String intervalDays = 'intervalDays';
  static const String nextAt = 'nextAt';
  static const String reminder = 'reminder';
  static const String updatedAt = 'updatedAt';
  static const String records = 'records';
  static const String records2 = 'records2';
  static const String phone3 = 'phone3';
  static const String records3 = 'records3';
}

/// 联系人 ⇄ trina_grid 行的双向适配与校验。
///
/// 只做数据转换，不依赖服务端；新增行的 UID 由 [ContactUid.generate] 生成。
class ContactGridAdapter {
  ContactGridAdapter._();

  static const List<String> types = <String>['A', 'B', 'C', 'D', 'E'];
  // 间隔天数不设上限（仅计算下次联系时做溢出保护）。

  /// 表格列定义（只创建一次，避免重建时丢失排序/筛选状态）。
  static List<TrinaColumn> columns() {
    return <TrinaColumn>[
      TrinaColumn(
        title: '联系时间',
        field: ContactGridFields.contactAt,
        type: TrinaColumnType.text(),
        width: 120,
        validator: validateDate,
      ),
      TrinaColumn(
        title: '间隔(天)',
        field: ContactGridFields.intervalDays,
        type: TrinaColumnType.number(),
        width: 90,
        textAlign: TrinaColumnTextAlign.center,
        validator: validateInterval,
      ),
      TrinaColumn(
        title: '下次联系',
        field: ContactGridFields.nextAt,
        type: TrinaColumnType.text(),
        width: 120,
        readOnly: true,
        enableEditingMode: false,
      ),
      TrinaColumn(
        title: '提醒',
        field: ContactGridFields.reminder,
        type: TrinaColumnType.text(),
        width: 90,
        readOnly: true,
        enableEditingMode: false,
        // 文案是「3天后 / 逾期2天」，按字符串排序没有业务含义。
        enableSorting: false,
        textAlign: TrinaColumnTextAlign.center,
      ),
      TrinaColumn(
        title: '姓名',
        field: ContactGridFields.name,
        type: TrinaColumnType.text(),
        width: 160,
        enableRowChecked: true,
      ),
      TrinaColumn(
        title: '电话1',
        field: ContactGridFields.phone,
        type: TrinaColumnType.text(),
        width: 150,
        validator: validatePhone,
      ),
      TrinaColumn(
        title: '电话1跟进记录',
        field: ContactGridFields.records,
        type: TrinaColumnType.text(),
        width: 220,
        readOnly: true,
        enableEditingMode: false,
        // 摘要由弹窗维护，按字符串排序会误导。
        enableSorting: false,
      ),
      TrinaColumn(
        title: '电话2',
        field: ContactGridFields.phone2,
        type: TrinaColumnType.text(),
        width: 140,
      ),
      TrinaColumn(
        title: '电话2跟进记录',
        field: ContactGridFields.records2,
        type: TrinaColumnType.text(),
        width: 220,
        readOnly: true,
        enableEditingMode: false,
        enableSorting: false,
      ),
      TrinaColumn(
        title: '电话3',
        field: ContactGridFields.phone3,
        type: TrinaColumnType.text(),
        width: 140,
      ),
      TrinaColumn(
        title: '电话3跟进记录',
        field: ContactGridFields.records3,
        type: TrinaColumnType.text(),
        width: 220,
        readOnly: true,
        enableEditingMode: false,
        enableSorting: false,
      ),
      TrinaColumn(
        title: '客户类型',
        field: ContactGridFields.type,
        type: TrinaColumnType.select(types),
        width: 80,
        textAlign: TrinaColumnTextAlign.center,
        validator: validateType,
        filterWidgetDelegate:
            const TrinaFilterColumnWidgetDelegate.multiSelect(),
      ),
      TrinaColumn(
        title: '标签',
        field: ContactGridFields.tag,
        type: TrinaColumnType.text(),
        width: 100,
      ),
      TrinaColumn(
        title: '备注',
        field: ContactGridFields.remark,
        type: TrinaColumnType.text(),
        width: 220,
      ),
      TrinaColumn(
        title: '更新时间',
        field: ContactGridFields.updatedAt,
        type: TrinaColumnType.text(),
        width: 150,
        readOnly: true,
        enableEditingMode: false,
      ),
    ];
  }

  /// 新建空白草稿行：电话为空，首次填写有效电话后才落库。
  static CustomerContact newDraft({DateTime? now}) {
    final DateTime at = now ?? DateTime.now();
    final String uid = ContactUid.generate();
    return CustomerContact(
      uid: uid,
      name: '',
      phone: '',
      tag: '客户',
      rating: 1,
      createdAt: at,
      note: <String, dynamic>{
        'uid': uid,
        'type': 'A',
        'remark': '',
        'intervalDays': 0,
      },
      version: 0,
      updatedAt: at,
    );
  }

  /// 联系人 → 表格行。
  static TrinaRow toRow(CustomerContact contact) {
    final DateTime? contactAt = contactTimeOf(contact);
    final DateTime? next = nextContactAt(contact);
    return TrinaRow(
      cells: <String, TrinaCell>{
        ContactGridFields.name: TrinaCell(value: contact.name),
        ContactGridFields.phone: TrinaCell(value: contact.phone),
        ContactGridFields.phone2: TrinaCell(value: contact.phone2 ?? ''),
        ContactGridFields.type: TrinaCell(
          value: '${contact.note['type'] ?? 'A'}',
        ),
        ContactGridFields.tag: TrinaCell(value: contact.tag),
        ContactGridFields.remark: TrinaCell(
          value: '${contact.note['remark'] ?? ''}',
        ),
        ContactGridFields.contactAt: TrinaCell(
          value: contactAt == null ? '' : formatDate(contactAt),
        ),
        ContactGridFields.intervalDays: TrinaCell(
          value: (contact.note['intervalDays'] as num?)?.toInt() ?? 0,
        ),
        ContactGridFields.nextAt: TrinaCell(
          value: next == null ? '' : formatDate(next),
        ),
        ContactGridFields.reminder: TrinaCell(
          value: next == null ? '' : reminderText(next),
        ),
        ContactGridFields.updatedAt: TrinaCell(
          value: formatDate(contact.updatedAt),
        ),
        ContactGridFields.records: TrinaCell(
          value: recordsSummary(contact.note['records']),
        ),
        ContactGridFields.records2: TrinaCell(
          value: recordsSummary(contact.note['records2']),
        ),
        ContactGridFields.phone3: TrinaCell(
          value: '${contact.note['phone3'] ?? ''}',
        ),
        ContactGridFields.records3: TrinaCell(
          value: recordsSummary(contact.note['records3']),
        ),
      },
    );
  }

  /// 表格行 → 联系人；电话为空时返回 null（草稿行不落库）。
  static CustomerContact? contactFromRow({
    required TrinaRow row,
    required CustomerContact base,
    required DateTime now,
  }) {
    final String phone = cellText(row, ContactGridFields.phone).trim();
    if (phone.isEmpty) return null;
    final String name = cellText(row, ContactGridFields.name).trim();
    final String phone2 = cellText(row, ContactGridFields.phone2).trim();
    final String phone3 = cellText(row, ContactGridFields.phone3).trim();
    final String type = cellText(
      row,
      ContactGridFields.type,
    ).trim().toUpperCase();
    final String tag = cellText(row, ContactGridFields.tag).trim();
    final String remark = cellText(row, ContactGridFields.remark).trim();
    final DateTime? contactAt = parseDate(
      cellText(row, ContactGridFields.contactAt),
    );
    final int interval = cellInt(row, ContactGridFields.intervalDays);

    final Map<String, dynamic> note = <String, dynamic>{
      ...base.note,
      'uid': base.uid,
      'type': type.isEmpty ? 'A' : type,
      'remark': remark,
      'intervalDays': interval,
    };
    if (contactAt == null) {
      note.remove('contactAt');
    } else {
      note['contactAt'] = contactAt.toIso8601String();
    }
    if (phone3.isEmpty) {
      note.remove('phone3');
    } else {
      note['phone3'] = phone3;
    }

    return CustomerContact(
      uid: base.uid,
      name: name.isEmpty ? phone : name,
      phone: phone,
      phone2: phone2.isEmpty ? null : phone2,
      tag: tag.isEmpty ? '客户' : tag,
      rating: base.rating,
      createdAt: base.createdAt,
      note: note,
      version: base.version + 1,
      updatedAt: now,
      deletedAt: base.deletedAt,
    );
  }

  /// 联系时间（note.contactAt）解析。
  static DateTime? contactTimeOf(CustomerContact contact) {
    final dynamic raw = contact.note['contactAt'];
    if (raw is! String) return null;
    return parseDate(raw);
  }

  /// 下次联系 = 联系时间 + 间隔天数；缺联系时间时返回 null。
  static DateTime? nextContactAt(CustomerContact contact) {
    final DateTime? base = contactTimeOf(contact);
    if (base == null) return null;
    final int days = (contact.note['intervalDays'] as num?)?.toInt() ?? 0;
    // 仅计算时对极端天数做溢出保护；存储值本身不限、可为负。
    final int safeDays = days > 3000000
        ? 3000000
        : (days < -3000000 ? -3000000 : days);
    return DateTime(
      base.year,
      base.month,
      base.day,
    ).add(Duration(days: safeDays));
  }

  /// 默认排序：按「下次联系」升序，无联系时间的排最后。
  ///
  /// 逾期项自然排在最前，符合「该打的电话先打」的使用顺序；同一天的
  /// 按更新时间倒序，让刚处理过的沉到后面。
  static int compareByNextContact(CustomerContact a, CustomerContact b) {
    final DateTime? na = nextContactAt(a);
    final DateTime? nb = nextContactAt(b);
    if (na == null && nb == null) return 0;
    if (na == null) return 1;
    if (nb == null) return -1;
    final int byDate = na.compareTo(nb);
    if (byDate != 0) return byDate;
    return b.updatedAt.compareTo(a.updatedAt);
  }

  /// 解析 `yyyy-MM-dd`、`yyyy/MM/dd` 或 ISO 时间。
  ///
  /// 纯日期格式先做严格校验：`DateTime.parse` 会把 `2026-02-31` 自动进位成
  /// 3 月 3 日，因此必须先比对月/日，避免把非法日期当成有效值。
  static DateTime? parseDate(String input) {
    final String text = input.trim();
    if (text.isEmpty) return null;
    final RegExpMatch? match = RegExp(r'^(\d{4})[/-](\d{1,2})[/-](\d{1,2})$')
        .firstMatch(text);
    if (match != null) {
      final int? year = int.tryParse(match.group(1)!);
      final int? month = int.tryParse(match.group(2)!);
      final int? day = int.tryParse(match.group(3)!);
      if (year == null || month == null || day == null) return null;
      final DateTime value = DateTime(year, month, day);
      if (value.year != year || value.month != month || value.day != day) {
        return null;
      }
      return value;
    }
    return DateTime.tryParse(text);
  }

  static String formatDate(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';

  /// 网格里的跟进记录摘要：显示时间最新的一条（乱序导入也能取对），多条时带条数。
  static String recordsSummary(Object? raw) {
    final PcRecordEntry? latest = latestRecordEntry(raw);
    if (latest == null) return '';
    final int count = recordItems(raw).length;
    final String line = formatRecordLine(latest.item);
    if (count == 1) return line;
    return '$line（共$count条）';
  }

  /// 单元格全量跟进记录：按时间稳定升序，每条一行（不截断）。
  static String fullRecordsText(Object? raw) {
    return buildRecordView(raw)
        .map((PcRecordEntry entry) => formatRecordLine(entry.item))
        .join('\n');
  }

  /// 把 note 里的跟进记录拆成只含 `at` / `text` 的干净列表。
  ///
  /// 兼容历史数据：纯字符串按无时间内容处理，避免脏字段透传到 UI。
  static List<Map<String, dynamic>> recordItems(Object? raw) {
    if (raw is! List) return const <Map<String, dynamic>>[];
    final List<Map<String, dynamic>> result = <Map<String, dynamic>>[];
    for (final Object? item in raw) {
      if (item is Map) {
        final String at = '${item['at'] ?? ''}'.trim();
        final String text = '${item['text'] ?? ''}'.trim();
        if (at.isEmpty && text.isEmpty) continue;
        result.add(<String, dynamic>{'at': at, 'text': text});
      } else {
        final String text = '$item'.trim();
        if (text.isNotEmpty) {
          result.add(<String, dynamic>{'at': '', 'text': text});
        }
      }
    }
    return result;
  }

  /// 单条记录 → `yyyy-MM-dd 内容`（[separator] 用于 xlsx 的「：」分隔）。
  static String formatRecordLine(
    Map<String, dynamic> item, {
    String separator = ' ',
  }) {
    final DateTime? at = parseDate('${item['at'] ?? ''}');
    final String text = '${item['text'] ?? ''}'.trim();
    if (at == null) return text;
    final String date = formatDate(at);
    return text.isEmpty ? date : '$date$separator$text';
  }

  static String formatDateTime(DateTime value) {
    final DateTime local = value.toLocal();
    return '${formatDate(local)} '
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
  }

  /// 提醒文案：负数表示逾期。
  static String reminderText(DateTime next, {DateTime? today}) {
    final DateTime now = today ?? DateTime.now();
    final DateTime base = DateTime(now.year, now.month, now.day);
    final DateTime target = DateTime(next.year, next.month, next.day);
    final int days = target.difference(base).inDays;
    if (days == 0) return '今天';
    if (days < 0) return '逾期${-days}天';
    return '$days天后';
  }

  static String? validatePhone(dynamic value, TrinaValidationContext context) {
    final String text = '${value ?? ''}'.trim();
    if (text.isEmpty) return '电话1不能为空';
    if (text.length > 30) return '电话1最多 30 个字符';
    return null;
  }

  static String? validateType(dynamic value, TrinaValidationContext context) {
    final String text = '${value ?? ''}'.trim().toUpperCase();
    if (!types.contains(text)) return '客户类型只能是 A–E';
    return null;
  }

  static String? validateInterval(
    dynamic value,
    TrinaValidationContext context,
  ) {
    final int? days = value is num ? value.toInt() : int.tryParse('$value');
    if (days == null) return '间隔天数必须是整数';
    return null;
  }

  static String? validateDate(dynamic value, TrinaValidationContext context) {
    final String text = '${value ?? ''}'.trim();
    if (text.isEmpty) return null;
    return parseDate(text) == null ? '日期格式：yyyy-MM-dd' : null;
  }

  static String cellText(TrinaRow row, String field) {
    final dynamic value = row.cells[field]?.value;
    return value == null ? '' : '$value';
  }

  static int cellInt(TrinaRow row, String field) {
    final dynamic value = row.cells[field]?.value;
    if (value is num) return value.toInt();
    return int.tryParse('${value ?? ''}'.trim()) ?? 0;
  }
}
