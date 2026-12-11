import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:auto_call_contract/auto_call_contract.dart';

import 'pc_xlsx_parser.dart';
import 'pc_xlsx_sheet.dart';
import 'pc_xlsx_static_parts.dart';

/// PC 固定模板 OOXML 写入器。
///
/// 直接生成 xlsx 的 XML 部件并 zip 打包，避免 `excel` 包在写入时丢失
/// 条件格式、自定义数字格式和隐藏列。
class PcXlsxFixedTemplate {
  PcXlsxFixedTemplate._();

  static Uint8List build({
    required List<CustomerContact> contacts,
    DateTime? now,
  }) {
    final Map<String, String> parts = buildParts(contacts: contacts, now: now);
    final Archive archive = Archive();
    for (final MapEntry<String, String> entry in parts.entries) {
      final List<int> bytes = utf8.encode(entry.value);
      archive.addFile(ArchiveFile(entry.key, bytes.length, bytes));
    }
    final List<int>? encoded = ZipEncoder().encode(archive);
    if (encoded == null) {
      throw StateError('Failed to encode xlsx archive');
    }
    return Uint8List.fromList(encoded);
  }

  /// 反向读取固定模板；不给 [sheetName] 时合并工作簿内所有工作表。
  static List<CustomerContact> parse(Uint8List bytes, {String? sheetName}) {
    return PcXlsxParser.parse(bytes, sheetName: sheetName);
  }

  static Map<String, String> buildParts({
    required List<CustomerContact> contacts,
    DateTime? now,
  }) {
    final Map<String, List<CustomerContact>> grouped = _groupByTag(contacts);
    final List<String> sheetNames = grouped.keys.toList(growable: false);
    final Map<String, String> parts = <String, String>{
      '[Content_Types].xml': PcXlsxStaticParts.contentTypesFor(
        sheetNames.length,
      ),
      '_rels/.rels': PcXlsxStaticParts.rootRels,
      'xl/workbook.xml': PcXlsxStaticParts.workbookFor(sheetNames),
      'xl/_rels/workbook.xml.rels': PcXlsxStaticParts.workbookRelsFor(
        sheetNames.length,
      ),
      'xl/styles.xml': PcXlsxStaticParts.styles,
    };
    for (int i = 0; i < sheetNames.length; i++) {
      parts['xl/worksheets/sheet${i + 1}.xml'] = PcXlsxSheet.build(
        contacts: grouped[sheetNames[i]]!,
        now: now,
        selected: i == 0,
      );
    }
    return parts;
  }

  /// 按标签分组：「客户」排第一，其余按名称排序；空标签归入「客户」。
  static Map<String, List<CustomerContact>> _groupByTag(
    List<CustomerContact> contacts,
  ) {
    final Map<String, List<CustomerContact>> grouped =
        <String, List<CustomerContact>>{};
    for (final CustomerContact contact in contacts) {
      grouped
          .putIfAbsent(_sheetName(contact.tag), () => <CustomerContact>[])
          .add(contact);
    }
    if (grouped.isEmpty) {
      return <String, List<CustomerContact>>{'客户': <CustomerContact>[]};
    }
    final List<String> keys = grouped.keys.toList()
      ..sort((String a, String b) {
        if (a == '客户') return -1;
        if (b == '客户') return 1;
        return a.compareTo(b);
      });
    // 净化后可能撞名，追加序号保证工作表名唯一。
    final Map<String, List<CustomerContact>> result =
        <String, List<CustomerContact>>{};
    for (final String key in keys) {
      String name = key;
      int suffix = 2;
      while (result.containsKey(name)) {
        name = '$key($suffix)';
        suffix++;
      }
      result[name] = grouped[key]!;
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
}
