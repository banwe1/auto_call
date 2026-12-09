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

  /// 反向读取固定模板；缺少隐藏元数据时生成新 UID。
  static List<CustomerContact> parse(
    Uint8List bytes, {
    String sheetName = '客户',
  }) {
    return PcXlsxParser.parse(bytes, sheetName: sheetName);
  }

  static Map<String, String> buildParts({
    required List<CustomerContact> contacts,
    DateTime? now,
  }) {
    return <String, String>{
      '[Content_Types].xml': PcXlsxStaticParts.contentTypes,
      '_rels/.rels': PcXlsxStaticParts.rootRels,
      'xl/workbook.xml': PcXlsxStaticParts.workbook,
      'xl/_rels/workbook.xml.rels': PcXlsxStaticParts.workbookRels,
      'xl/styles.xml': PcXlsxStaticParts.styles,
      'xl/worksheets/sheet1.xml': PcXlsxSheet.build(
        contacts: contacts,
        now: now,
      ),
    };
  }
}
