import 'dart:collection';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/table/contact_table_columns.dart';

/// 联系人行高的按需缓存。
///
/// 行高由 [contactRowHeight] 按每列真实文本用 [TextPainter] 测量，成本较高。
/// 大工作表（数千行）如果每次 build 全量测高会阻塞主线程，因此这里只在行首次
/// 进入视口时计算，并按联系人对象身份与列布局失效。
class ContactTableRowHeightCache {
  ContactTableRowHeightCache({this.maxEntries = 20000});

  /// 最大缓存行数；超过后按插入顺序淘汰最旧项。
  final int maxEntries;

  final LinkedHashMap<String, _RowHeightEntry> _entries =
      LinkedHashMap<String, _RowHeightEntry>();

  late List<ContactTableColumn> _columns;
  late Map<String, double> _widths;
  late double _fontSize;
  late String _fontFamily;
  late int _recordsMaxLines;
  String _layoutSignature = '';

  /// 已执行的行高计算次数（测试用）。
  int computeCount = 0;

  /// 当前缓存条目数（测试用）。
  int get length => _entries.length;

  /// 配置当前列布局；布局变化时清空全部缓存。
  void configure({
    required List<ContactTableColumn> columns,
    required Map<String, double> widths,
    required double fontSize,
    required String fontFamily,
    required int recordsMaxLines,
    required bool showGridBorders,
  }) {
    final String signature = _signatureOf(
      columns: columns,
      widths: widths,
      fontSize: fontSize,
      fontFamily: fontFamily,
      recordsMaxLines: recordsMaxLines,
      showGridBorders: showGridBorders,
    );
    if (signature == _layoutSignature) return;
    _layoutSignature = signature;
    _entries.clear();
    _columns = columns;
    _widths = widths;
    _fontSize = fontSize;
    _fontFamily = fontFamily;
    _recordsMaxLines = recordsMaxLines;
  }

  /// 取联系人行高；联系人对象被替换时重新计算。
  double heightFor(CustomerContact contact) {
    final _RowHeightEntry? cached = _entries[contact.uid];
    if (cached != null &&
        identical(cached.contact, contact) &&
        cached.version == contact.version) {
      return cached.height;
    }
    computeCount++;
    final double height = contactRowHeight(
      contact,
      columns: _columns,
      widths: _widths,
      fontSize: _fontSize,
      fontFamily: _fontFamily,
      recordsMaxLines: _recordsMaxLines,
    );
    _entries[contact.uid] = _RowHeightEntry(
      contact: contact,
      version: contact.version,
      height: height,
    );
    while (_entries.length > maxEntries && _entries.isNotEmpty) {
      _entries.remove(_entries.keys.first);
    }
    return height;
  }

  void clear() {
    _entries.clear();
  }

  static String _signatureOf({
    required List<ContactTableColumn> columns,
    required Map<String, double> widths,
    required double fontSize,
    required String fontFamily,
    required int recordsMaxLines,
    required bool showGridBorders,
  }) {
    final StringBuffer buffer = StringBuffer()
      ..write(fontSize)
      ..write('|')
      ..write(fontFamily)
      ..write('|')
      ..write(recordsMaxLines)
      ..write('|')
      ..write(showGridBorders);
    for (final ContactTableColumn column in columns) {
      buffer
        ..write('|')
        ..write(column.key)
        ..write('=')
        ..write(widths[column.key] ?? column.width);
    }
    return buffer.toString();
  }
}

class _RowHeightEntry {
  const _RowHeightEntry({
    required this.contact,
    required this.version,
    required this.height,
  });

  final CustomerContact contact;
  final int version;
  final double height;
}
