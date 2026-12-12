import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/contact_grid_adapter.dart';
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

/// 固定在最左侧的复选框列宽。
const double kCheckboxColumnWidth = 40;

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
  final int? diff = _reminderDiff(contact, today: today);
  if (diff == null) return null;
  if (diff < 0) return const Color(0xFFFDECEA);
  if (diff == 0) return const Color(0xFFF4EBFF);
  if (diff == 1) return const Color(0xFFFFF7CC);
  return null;
}

/// 与背景配套的文字色。
Color? contactStatusForeground(CustomerContact contact, {DateTime? today}) {
  final int? diff = _reminderDiff(contact, today: today);
  if (diff == null) return null;
  if (diff < 0) return const Color(0xFFB42318);
  if (diff == 0) return const Color(0xFF6941C6);
  if (diff == 1) return const Color(0xFF8A6D00);
  return null;
}

int? _reminderDiff(CustomerContact contact, {DateTime? today}) {
  final DateTime? next = ContactGridAdapter.nextContactAt(contact);
  if (next == null) return null;
  final DateTime now = today ?? DateTime.now();
  final DateTime base = DateTime(now.year, now.month, now.day);
  final DateTime target = DateTime(next.year, next.month, next.day);
  return target.difference(base).inDays;
}

/// 行高：单行 32（紧凑），跟进记录/备注按实际换行估算增高，保证全量可见。
double contactRowHeight(CustomerContact contact) {
  int lines = 1;
  int recordLines = 0;
  for (final String key in <String>['records', 'records2', 'records3']) {
    for (final Map<String, dynamic> item in ContactGridAdapter.recordItems(
      contact.note[key],
    )) {
      recordLines += _visualLines(
        ContactGridAdapter.formatRecordLine(item),
        30,
      );
    }
  }
  if (recordLines > lines) lines = recordLines;
  final int remarkLines = _visualLines('${contact.note['remark'] ?? ''}', 28);
  if (remarkLines > lines) lines = remarkLines;
  final double base = 20.0 + (lines - 1) * 18.0 + 12.0;
  return base < 32.0 ? 32.0 : base;
}

int _visualLines(String text, int charsPerLine) {
  if (text.isEmpty) return 0;
  return (text.length + charsPerLine - 1) ~/ charsPerLine;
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
