/// RFC4180 CSV 读取（纯 Dart，无依赖）。
///
/// 支持：逗号分隔、`"..."` 引号字段、引号内换行与逗号、`""` 转义为单个引号、
/// CRLF / LF / CR 行尾、UTF-8 BOM。返回二维字符串表（含可能的空行，交由调用方过滤）。
class PcCsvReader {
  PcCsvReader._();

  static List<List<String>> parse(String text) {
    String source = text;
    if (source.isNotEmpty && source.codeUnitAt(0) == 0xFEFF) {
      source = source.substring(1); // 去 BOM
    }
    final List<List<String>> rows = <List<String>>[];
    List<String> row = <String>[];
    final StringBuffer field = StringBuffer();
    bool inQuotes = false;
    int i = 0;
    while (i < source.length) {
      final String ch = source[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < source.length && source[i + 1] == '"') {
            field.write('"');
            i += 2;
            continue;
          }
          inQuotes = false;
          i++;
          continue;
        }
        field.write(ch);
        i++;
        continue;
      }
      if (ch == '"') {
        inQuotes = true;
        i++;
        continue;
      }
      if (ch == ',') {
        row.add(field.toString());
        field.clear();
        i++;
        continue;
      }
      if (ch == '\r' || ch == '\n') {
        if (ch == '\r' && i + 1 < source.length && source[i + 1] == '\n') {
          i++;
        }
        row.add(field.toString());
        field.clear();
        rows.add(row);
        row = <String>[];
        i++;
        continue;
      }
      field.write(ch);
      i++;
    }
    if (field.isNotEmpty || row.isNotEmpty) {
      row.add(field.toString());
      rows.add(row);
    }
    return rows;
  }
}
