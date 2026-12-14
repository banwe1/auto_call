import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/contact_grid_adapter.dart';
import 'package:auto_call_pc/pc_hub/table/contact_records_view_model.dart';
import 'package:material_ui/material_ui.dart';

/// 联系人表格的列定义。
///
/// `key` 与 [ContactGridAdapter] 的字段/派生字段一一对应；`extra1..3` 是模板预留列。
class ContactTableColumn {
  const ContactTableColumn({
    required this.key,
    required this.title,
    required this.width,
    this.align = TextAlign.left,
    this.sortable = false,
    this.multiline = false,
  });

  final String key;
  final String title;
  final double width;
  final TextAlign align;
  final bool sortable;
  final bool multiline;
}

/// 17 个数据列（复选框列由表格自身固定在最左，不在列表内）。
const List<ContactTableColumn> kContactTableColumns = <ContactTableColumn>[
  ContactTableColumn(
    key: 'contactAt',
    title: '联系时间',
    width: 120,
    sortable: true,
  ),
  ContactTableColumn(
    key: 'intervalDays',
    title: '间隔',
    width: 70,
    align: TextAlign.right,
    sortable: true,
  ),
  ContactTableColumn(key: 'nextAt', title: '下次联系', width: 110, sortable: true),
  ContactTableColumn(
    key: 'reminder',
    title: '提醒',
    width: 90,
    align: TextAlign.center,
    sortable: true,
  ),
  ContactTableColumn(key: 'name', title: '姓名', width: 150, sortable: true),
  ContactTableColumn(key: 'phone', title: '电话1', width: 130, sortable: true),
  ContactTableColumn(
    key: 'records',
    title: '电话1跟进记录',
    width: 260,
    multiline: true,
  ),
  ContactTableColumn(key: 'phone2', title: '电话2', width: 120, sortable: true),
  ContactTableColumn(
    key: 'records2',
    title: '电话2跟进记录',
    width: 260,
    multiline: true,
  ),
  ContactTableColumn(key: 'phone3', title: '电话3', width: 120, sortable: true),
  ContactTableColumn(
    key: 'records3',
    title: '电话3跟进记录',
    width: 260,
    multiline: true,
  ),
  ContactTableColumn(
    key: 'type',
    title: '客户类型',
    width: 90,
    align: TextAlign.center,
    sortable: true,
  ),
  ContactTableColumn(key: 'extra1', title: '其他信息①', width: 110),
  ContactTableColumn(key: 'extra2', title: '其他信息②', width: 110),
  ContactTableColumn(key: 'extra3', title: '其他信息③', width: 110),
  ContactTableColumn(
    key: 'lastDialedAt',
    title: '最近拨打',
    width: 130,
    sortable: true,
  ),
  ContactTableColumn(
    key: 'dialCount',
    title: '次数',
    width: 70,
    align: TextAlign.right,
    sortable: true,
  ),
  ContactTableColumn(
    key: 'updatedAt',
    title: '更新时间',
    width: 140,
    sortable: true,
  ),
  ContactTableColumn(
    key: 'remark',
    title: '备注',
    width: 220,
    sortable: true,
    multiline: true,
  ),
];

/// 固定在最左侧的复选框列宽（需容纳复选框 + 批量菜单 + 快捷拨号按钮）。
const double kCheckboxColumnWidth = 80;

/// 相邻列单元格之间的横向留白（列间距），不新增竖线。
const double kColumnGap = 8;

/// 单元格内部横向内边距。
const double kCellHorizontalPadding = 8;

/// 单元格内部纵向内边距。
const double kCellVerticalPadding = 12;

/// 行最小高度（单行紧凑）。
const double kMinRowHeight = 44;

/// 冻结（固定在最左侧、不随横向滚动）的列 key。
///
/// 与 WPS 表格一致：数据列默认不冻结，仅左侧复选框列固定；姓名随横向滚动。
const Set<String> kFrozenColumnKeys = <String>{};

/// 冻结列（不含复选框列），按定义顺序。
final List<ContactTableColumn> kFrozenColumns = kContactTableColumns
    .where((ContactTableColumn c) => kFrozenColumnKeys.contains(c.key))
    .toList(growable: false);

/// 需要横向滚动的列（除冻结列外的全部列）。
final List<ContactTableColumn> kScrollableColumns = kContactTableColumns
    .where((ContactTableColumn c) => !kFrozenColumnKeys.contains(c.key))
    .toList(growable: false);

/// 冻结列总宽（不含复选框列）。
final double kFrozenWidth = kFrozenColumns.fold<double>(
  0,
  (double sum, ContactTableColumn c) => sum + c.width,
);

/// 联系人所属页签（空标签归入「客户」）。
String contactTagOf(CustomerContact contact) {
  final String tag = contact.tag.trim();
  return tag.isEmpty ? '客户' : tag;
}

/// 单元格展示文本（不返回 null，空值就是空串）。
String contactCellText(ContactTableColumn column, CustomerContact contact) {
  switch (column.key) {
    case 'contactAt':
      final DateTime? at = ContactGridAdapter.contactTimeOf(contact);
      return at == null ? '' : ContactGridAdapter.formatDate(at);
    case 'intervalDays':
      return '${(contact.note['intervalDays'] as num?)?.toInt() ?? 0}';
    case 'nextAt':
      final DateTime? next = ContactGridAdapter.nextContactAt(contact);
      return next == null ? '' : ContactGridAdapter.formatDate(next);
    case 'reminder':
      final DateTime? next = ContactGridAdapter.nextContactAt(contact);
      return next == null ? '' : ContactGridAdapter.reminderText(next);
    case 'name':
      return contact.name;
    case 'phone':
      return contact.phone;
    case 'phone2':
      return contact.phone2 ?? '';
    case 'phone3':
      return '${contact.note['phone3'] ?? ''}';
    case 'records':
      return ContactGridAdapter.fullRecordsText(contact.note['records']);
    case 'records2':
      return ContactGridAdapter.fullRecordsText(contact.note['records2']);
    case 'records3':
      return ContactGridAdapter.fullRecordsText(contact.note['records3']);
    case 'type':
      return '${contact.note['type'] ?? 'A'}';
    case 'lastDialedAt':
      final DateTime? dialed = DateTime.tryParse(
        '${contact.note['dialedAt'] ?? ''}',
      );
      return dialed == null ? '' : ContactGridAdapter.formatDate(dialed);
    case 'dialCount':
      final int count = (contact.note['dialCount'] as num?)?.toInt() ?? 0;
      return count <= 0 ? '' : '$count';
    case 'updatedAt':
      return ContactGridAdapter.formatDate(contact.updatedAt);
    case 'remark':
      return '${contact.note['remark'] ?? ''}';
    case 'extra1':
    case 'extra2':
    case 'extra3':
      return '';
    default:
      return '';
  }
}

/// 4 个状态列的背景色：逾期红 / 今天紫 / 明天黄 / 其他无色。
Color? contactStatusBackground(CustomerContact contact, {DateTime? today}) {
  final int? diff = contactReminderDiff(contact, today: today);
  if (diff == null) return null;
  if (diff < 0) return const Color(0xFFFDECEA);
  if (diff == 0) return const Color(0xFFF4EBFF);
  if (diff == 1) return const Color(0xFFFFF7CC);
  return null;
}

/// 与背景配套的文字色。
Color? contactStatusForeground(CustomerContact contact, {DateTime? today}) {
  final int? diff = contactReminderDiff(contact, today: today);
  if (diff == null) return null;
  if (diff < 0) return const Color(0xFFB42318);
  if (diff == 0) return const Color(0xFF6941C6);
  if (diff == 1) return const Color(0xFF8A6D00);
  return null;
}

/// 状态染色的 4 个列：联系时间 / 间隔 / 下次联系 / 提醒。
/// 状态色只作用于这些列（不再整行染色），其余列保持默认文字色。
const Set<String> kContactStatusColumnKeys = <String>{
  'contactAt',
  'intervalDays',
  'nextAt',
  'reminder',
};

/// 提醒差值（天）：负数逾期、0 今天、正数未来；无下次联系返回 null。
int? contactReminderDiff(CustomerContact contact, {DateTime? today}) {
  final DateTime? next = ContactGridAdapter.nextContactAt(contact);
  if (next == null) return null;
  final DateTime now = today ?? DateTime.now();
  final DateTime base = DateTime(now.year, now.month, now.day);
  final DateTime target = DateTime(next.year, next.month, next.day);
  return target.difference(base).inDays;
}

/// 行高：按各列真实文本宽度用 [TextPainter] 测高，取最大列高 + 上下内边距，
/// **不设上限**（所有列内容都能完整显示，不再按字符数估算导致裁切）。
double contactRowHeight(
  CustomerContact contact, {
  List<ContactTableColumn> columns = kContactTableColumns,
  Map<String, double>? widths,
  double fontSize = 12.5,
  String fontFamily = '',
  int recordsMaxLines = kRecordsMaxVisibleLines,
}) {
  double maxText = 0;
  final String? family = fontFamily.isEmpty ? null : fontFamily;
  for (final ContactTableColumn column in columns) {
    final String text = contactCellText(column, contact);
    if (text.isEmpty) continue;
    final bool isRecordsColumn =
        column.key == 'records' ||
        column.key == 'records2' ||
        column.key == 'records3';
    final double width =
        (widths?[column.key] ?? column.width) - kCellHorizontalPadding * 2;
    if (width <= 0) continue;
    final TextPainter painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontSize: fontSize, height: 1.35, fontFamily: family),
      ),
      textDirection: TextDirection.ltr,
      maxLines: isRecordsColumn ? recordsMaxLines : null,
    )..layout(maxWidth: width);
    double cellHeight = painter.height;
    if (isRecordsColumn) {
      final double cap = recordsViewportMaxHeight(
        fontSize,
        maxLines: recordsMaxLines,
      );
      if (cellHeight > cap) cellHeight = cap;
    }
    if (cellHeight > maxText) maxText = cellHeight;
    painter.dispose();
  }
  final double content = maxText + kCellVerticalPadding * 2;
  return content < kMinRowHeight ? kMinRowHeight : content;
}

/// 按列排序；无值的记录排最后。
int compareContacts(CustomerContact a, CustomerContact b, String key) {
  int byNullableDate(DateTime? x, DateTime? y) {
    if (x == null && y == null) return 0;
    if (x == null) return 1;
    if (y == null) return -1;
    return x.compareTo(y);
  }

  switch (key) {
    case 'contactAt':
      return byNullableDate(
        ContactGridAdapter.contactTimeOf(a),
        ContactGridAdapter.contactTimeOf(b),
      );
    case 'nextAt':
    case 'reminder':
      return byNullableDate(
        ContactGridAdapter.nextContactAt(a),
        ContactGridAdapter.nextContactAt(b),
      );
    case 'intervalDays':
      final int x = (a.note['intervalDays'] as num?)?.toInt() ?? 0;
      final int y = (b.note['intervalDays'] as num?)?.toInt() ?? 0;
      return x.compareTo(y);
    case 'lastDialedAt':
      return byNullableDate(
        DateTime.tryParse('${a.note['dialedAt'] ?? ''}'),
        DateTime.tryParse('${b.note['dialedAt'] ?? ''}'),
      );
    case 'dialCount':
      final int x = (a.note['dialCount'] as num?)?.toInt() ?? 0;
      final int y = (b.note['dialCount'] as num?)?.toInt() ?? 0;
      return x.compareTo(y);
    case 'updatedAt':
      return a.updatedAt.compareTo(b.updatedAt);
    case 'name':
      return a.name.compareTo(b.name);
    case 'phone':
      return a.phone.compareTo(b.phone);
    case 'phone2':
      return (a.phone2 ?? '').compareTo(b.phone2 ?? '');
    case 'phone3':
      return '${a.note['phone3'] ?? ''}'.compareTo('${b.note['phone3'] ?? ''}');
    case 'type':
      return '${a.note['type'] ?? ''}'.compareTo('${b.note['type'] ?? ''}');
    case 'remark':
      return '${a.note['remark'] ?? ''}'.compareTo('${b.note['remark'] ?? ''}');
    default:
      return 0;
  }
}

// === 行内编辑相关 ===

final RegExp _phonePattern = RegExp(r'^[+0-9][0-9+\-() ]{4,19}$');

/// 该列是否支持行内编辑。
bool contactCellEditable(ContactTableColumn column) {
  switch (column.key) {
    case 'name':
    case 'phone':
    case 'phone2':
    case 'phone3':
    case 'type':
    case 'remark':
    case 'extra1':
    case 'extra2':
    case 'extra3':
    case 'contactAt':
    case 'intervalDays':
      return true;
    default:
      return false;
  }
}

/// 单元格进入编辑时显示的文本（日期按 yyyy-MM-dd，interval 为整数）。
String contactCellEditText(ContactTableColumn column, CustomerContact contact) {
  switch (column.key) {
    case 'contactAt':
      final DateTime? at = ContactGridAdapter.contactTimeOf(contact);
      return at == null ? '' : ContactGridAdapter.formatDate(at);
    case 'intervalDays':
      return '${(contact.note['intervalDays'] as num?)?.toInt() ?? 0}';
    case 'phone3':
      return '${contact.note['phone3'] ?? ''}';
    case 'type':
      return '${contact.note['type'] ?? 'A'}';
    case 'remark':
      return '${contact.note['remark'] ?? ''}';
    case 'extra1':
    case 'extra2':
    case 'extra3':
      return '${contact.note[column.key] ?? ''}';
    default:
      return contactCellText(column, contact);
  }
}

/// 校验行内编辑输入；返回错误信息，null 表示通过。
String? validateCellInput(ContactTableColumn column, String value) {
  final String text = value.trim();
  switch (column.key) {
    case 'phone':
      if (text.isEmpty) return '电话1不能为空';
      if (!_phonePattern.hasMatch(text)) return '电话格式不正确';
      return null;
    case 'phone2':
    case 'phone3':
      if (text.isEmpty) return null;
      if (!_phonePattern.hasMatch(text)) return '电话格式不正确';
      return null;
    case 'intervalDays':
      final int? days = int.tryParse(text);
      if (days == null) return '间隔必须是整数';
      if (days < 0 || days > ContactGridAdapter.maxIntervalDays) {
        return '间隔需在 0–${ContactGridAdapter.maxIntervalDays} 天';
      }
      return null;
    case 'contactAt':
      if (text.isEmpty) return null;
      if (ContactGridAdapter.parseDate(text) == null) {
        return '日期格式应为 yyyy-MM-dd';
      }
      return null;
    case 'type':
      if (text.isEmpty) return null;
      if (!RegExp(r'^[A-Ea-e]$').hasMatch(text)) return '客户类型只能是 A–E';
      return null;
    default:
      return null;
  }
}

/// 行内编辑后重建整条记录。
///
/// `CustomerContact.copyWith` 无法把 phone2 清回 null，因此必须整对象重造，
/// 与 `_ContactEditorDialog._submit` 的口径保持一致：版本 +1、updatedAt 刷新。
CustomerContact buildContactWithCellEdit(
  CustomerContact source,
  ContactTableColumn column,
  String value, {
  DateTime? now,
}) {
  final DateTime at = now ?? DateTime.now();
  final String text = value.trim();
  final Map<String, dynamic> note = <String, dynamic>{...source.note};
  String name = source.name;
  String phone = source.phone;
  String? phone2 = source.phone2;
  final String tag = source.tag;

  switch (column.key) {
    case 'name':
      name = text;
    case 'phone':
      phone = text;
    case 'phone2':
      phone2 = text.isEmpty ? null : text;
    case 'phone3':
      if (text.isEmpty) {
        note.remove('phone3');
      } else {
        note['phone3'] = text;
      }
    case 'type':
      note['type'] = text.isEmpty ? 'A' : text.toUpperCase();
    case 'remark':
      if (text.isEmpty) {
        note.remove('remark');
      } else {
        note['remark'] = text;
      }
    case 'extra1':
    case 'extra2':
    case 'extra3':
      if (text.isEmpty) {
        note.remove(column.key);
      } else {
        note[column.key] = text;
      }
    case 'contactAt':
      final DateTime? parsed = ContactGridAdapter.parseDate(text);
      if (parsed == null) {
        note.remove('contactAt');
      } else {
        note['contactAt'] = parsed.toIso8601String();
      }
    case 'intervalDays':
      note['intervalDays'] = (int.tryParse(text) ?? 0).clamp(
        0,
        ContactGridAdapter.maxIntervalDays,
      );
    default:
      break;
  }

  return CustomerContact(
    uid: source.uid,
    name: name,
    phone: phone,
    phone2: phone2,
    tag: tag,
    rating: source.rating,
    createdAt: source.createdAt,
    note: note,
    version: source.version + 1,
    updatedAt: at,
    deletedAt: source.deletedAt,
  );
}
