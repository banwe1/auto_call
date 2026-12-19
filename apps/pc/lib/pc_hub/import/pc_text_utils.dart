/// 导入文本清洗的通用工具（纯 Dart，无 Flutter 依赖）。
///
/// 只做匹配/落库前的归一化，不改变业务语义；供日期、号码、跟进记录解析共用。
class PcTextUtils {
  PcTextUtils._();

  /// 全角数字与常见分隔符转半角，去掉零宽字符与 BOM，并 `trim()`。
  ///
  /// 便于正则匹配；括号等其它符号保持原样（号码清洗会另行剔除非数字）。
  static String toHalfWidth(String input) {
    final StringBuffer out = StringBuffer();
    for (final int rune in input.runes) {
      if (rune == 0x200B ||
          rune == 0x200C ||
          rune == 0x200D ||
          rune == 0xFEFF) {
        continue;
      }
      if (rune >= 0xFF10 && rune <= 0xFF19) {
        out.writeCharCode(rune - 0xFF10 + 0x30); // ０-９ → 0-9
        continue;
      }
      switch (rune) {
        case 0xFF1A: // ：
          out.writeCharCode(0x3A);
        case 0xFF0F: // ／
          out.writeCharCode(0x2F);
        case 0xFF0E: // ．
          out.writeCharCode(0x2E);
        case 0xFF0D: // －
        case 0x2014: // —
          out.writeCharCode(0x2D);
        case 0x00A0: // 不间断空格
        case 0x3000: // 全角空格
          out.writeCharCode(0x20);
        default:
          out.writeCharCode(rune);
      }
    }
    return out.toString().trim();
  }
}
