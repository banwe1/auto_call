import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/contact_grid_adapter.dart';

/// Excel / 在线表格剪贴板内容的 TSV 解析与联系人映射。
///
/// 只做纯文本处理（不读剪贴板、不碰服务端），便于单测覆盖边界。
class TsvPaste {
  TsvPaste._();

  /// 粘贴列顺序，与 Excel 固定模板前 8 列一致：
  /// 姓名 / 电话1 / 电话2 / 类型 / 标签 / 备注 / 联系时间 / 间隔(天)。
  static const List<String> fields = <String>[
    'name',
    'phone',
    'phone2',
    'type',
    'tag',
    'remark',
    'contactAt',
    'intervalDays',
  ];

  /// 电话比对键：只保留数字，避免 `138-0000-0000` 与 `13800000000` 被当成两条。
  static String phoneKey(String phone) {
    return phone.replaceAll(RegExp(r'\D'), '');
  }

  /// 按 Excel 复制规则解析。
  ///
  /// - 单元格以制表符分隔，行以 CRLF / LF 分隔；
  /// - 含制表符、换行或引号的单元格由双引号包裹，内部双引号写作两个；
  /// - 兼容 UTF-8 BOM；全空行与末尾空行忽略；空输入返回空列表。
  static List<List<String>> parse(String input) {
    String text = input;
    if (text.startsWith('\uFEFF')) text = text.substring(1);

    final List<List<String>> rows = <List<String>>[];
    List<String> row = <String>[];
    final StringBuffer cell = StringBuffer();
    bool quoted = false;

    void endCell() {
      row.add(cell.toString());
      cell.clear();
    }

    void endRow() {
      endCell();
      if (row.any((String value) => value.trim().isNotEmpty)) {
        rows.add(row);
      }
      row = <String>[];
    }

    int i = 0;
    while (i < text.length) {
      final String ch = text[i];
      if (quoted) {
        if (ch == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            cell.write('"');
            i += 2;
            continue;
          }
          quoted = false;
          i += 1;
          continue;
        }
        cell.write(ch);
        i += 1;
        continue;
      }
      if (ch == '"' && cell.isEmpty) {
        quoted = true;
        i += 1;
        continue;
      }
      if (ch == '\t') {
        endCell();
        i += 1;
        continue;
      }
      if (ch == '\r') {
        i += 1;
        continue;
      }
      if (ch == '\n') {
        endRow();
        i += 1;
        continue;
      }
      cell.write(ch);
      i += 1;
    }
    if (cell.isNotEmpty || row.isNotEmpty) endRow();
    return rows;
  }

  /// 把解析出的行映射成联系人：电话为空的行跳过，
  /// 与本机已有记录同电话的视为「更新」，其余视为「新增」。
  static TsvPasteResult toContacts(
    List<List<String>> rows, {
    required Iterable<CustomerContact> existing,
    DateTime? now,
  }) {
    final DateTime at = now ?? DateTime.now();
    final Map<String, CustomerContact> byPhone = <String, CustomerContact>{};
    for (final CustomerContact contact in existing) {
      if (contact.deletedAt != null) continue;
      final String key = phoneKey(contact.phone);
      if (key.isEmpty) continue;
      byPhone.putIfAbsent(key, () => contact);
    }

    final List<CustomerContact> contacts = <CustomerContact>[];
    int added = 0;
    int updated = 0;
    int skipped = 0;
    for (final List<String> cells in rows) {
      final String phone = _cell(cells, 1);
      if (phone.isEmpty) {
        skipped += 1;
        continue;
      }
      final CustomerContact? base = byPhone[phoneKey(phone)];
      final CustomerContact? contact = contactFromCells(
        cells,
        base: base,
        now: at,
      );
      if (contact == null) {
        skipped += 1;
        continue;
      }
      if (base == null) {
        added += 1;
      } else {
        updated += 1;
      }
      byPhone[phoneKey(contact.phone)] = contact;
      contacts.add(contact);
    }
    return TsvPasteResult(
      contacts: contacts,
      added: added,
      updated: updated,
      skipped: skipped,
    );
  }

  /// 由一行单元格构造联系人；电话为空返回 null。
  ///
  /// [base] 非空时按「更新已有记录」处理：保留 UID、创建时间与评分，版本 +1；
  /// 为空时按新建处理，版本从 1 起（与固定模板导入口径一致）。
  static CustomerContact? contactFromCells(
    List<String> cells, {
    CustomerContact? base,
    DateTime? now,
  }) {
    final String phone = _cell(cells, 1);
    if (phone.isEmpty) return null;
    final DateTime at = now ?? DateTime.now();
    final String type = _cell(cells, 3).toUpperCase();
    final DateTime? contactAt = ContactGridAdapter.parseDate(_cell(cells, 6));
    final int interval = int.tryParse(_cell(cells, 7)) ?? 0;
    final String uid = base?.uid ?? ContactUid.generate();

    final Map<String, dynamic> note = <String, dynamic>{
      ...?base?.note,
      'uid': uid,
      'type': type.isEmpty ? 'A' : type,
      'remark': _cell(cells, 5),
      'intervalDays': interval.clamp(0, ContactGridAdapter.maxIntervalDays),
    };
    if (contactAt == null) {
      note.remove('contactAt');
    } else {
      note['contactAt'] = contactAt.toIso8601String();
    }

    return CustomerContact(
      uid: uid,
      name: _cell(cells, 0).isEmpty ? phone : _cell(cells, 0),
      phone: phone,
      phone2: _cell(cells, 2).isEmpty ? null : _cell(cells, 2),
      tag: _cell(cells, 4).isEmpty ? (base?.tag ?? '客户') : _cell(cells, 4),
      rating: base?.rating ?? 1,
      createdAt: base?.createdAt ?? at,
      note: note,
      version: (base?.version ?? 0) + 1,
      updatedAt: at,
      deletedAt: base?.deletedAt,
    );
  }

  /// 把联系人导出为 TSV（列顺序同 [fields]），供复制到 Excel / 再粘贴。
  static String toTsv(Iterable<CustomerContact> contacts) {
    final List<String> lines = <String>[];
    for (final CustomerContact contact in contacts) {
      final DateTime? at = ContactGridAdapter.contactTimeOf(contact);
      final List<String> cells = <String>[
        contact.name,
        contact.phone,
        contact.phone2 ?? '',
        '${contact.note['type'] ?? 'A'}',
        contact.tag,
        '${contact.note['remark'] ?? ''}',
        at == null ? '' : ContactGridAdapter.formatDate(at),
        '${(contact.note['intervalDays'] as num?)?.toInt() ?? 0}',
      ];
      lines.add(cells.map(_escapeCell).join('\t'));
    }
    return lines.join('\n');
  }

  static String _escapeCell(String value) {
    if (value.contains('\t') || value.contains('\n') || value.contains('"')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  static String _cell(List<String> cells, int index) {
    if (index >= cells.length) return '';
    return cells[index].trim();
  }
}

/// 粘贴结果统计。
class TsvPasteResult {
  const TsvPasteResult({
    required this.contacts,
    required this.added,
    required this.updated,
    required this.skipped,
  });

  final List<CustomerContact> contacts;
  final int added;
  final int updated;
  final int skipped;
}
