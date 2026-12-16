/// WPS 选号清洗结果。
class WpsCleanResult {
  const WpsCleanResult({
    required this.accepted,
    required this.duplicated,
    required this.rejected,
  });

  /// 规范化后的号码（已去重、已按上限截断，保持输入顺序）。
  final List<String> accepted;

  /// 因重复被去掉的条数。
  final int duplicated;

  /// 因非法（或超出上限）被去掉的条数。
  final int rejected;

  bool get isEmpty => accepted.isEmpty;
}

/// 把号码规范化：全角数字转半角、去掉空格/连字符/括号等分隔符，
/// 只保留数字，最多保留一个前导 `+`。
///
/// 兼容 `13800000000`、`138-0000-0000`、含空格、全角数字等写法。
String normalizePhone(String raw) {
  final StringBuffer buffer = StringBuffer();
  for (final int unit in raw.trim().codeUnits) {
    int u = unit;
    // 全角数字 ０-９（U+FF10..U+FF19）→ 半角 0-9。
    if (u >= 0xFF10 && u <= 0xFF19) u = u - 0xFF10 + 0x30;
    // 全角空格直接丢弃。
    if (u == 0x3000) continue;
    if (u >= 0x30 && u <= 0x39) {
      buffer.writeCharCode(u);
    } else if (unit == 0x2B) {
      // 半角 `+`；仅作前导保留。
      buffer.write('+');
    }
    // 其它字符（空格、-、()、. 等）一律丢弃。
  }
  String text = buffer.toString();
  // 只保留一个前导 +，其余 + 去掉。
  if (text.startsWith('+')) {
    text = '+${text.substring(1).replaceAll('+', '')}';
  } else {
    text = text.replaceAll('+', '');
  }
  return text;
}

/// 有效号码判定：与 dial_selection.isDialablePhone 口径一致（数字≥3 位）。
bool isDialableNormalized(String phone) {
  int digits = 0;
  for (final int unit in phone.codeUnits) {
    if (unit >= 0x30 && unit <= 0x39) digits++;
  }
  return digits >= 3;
}

/// 清洗 WPS 传入号码：规范化 → 过滤非法 → 去重 → 截断前 [maxNumbers]。
///
/// 顺序固定：先规范化，再判非法，再去重，最后判上限；保证规则与 Hub
/// 现有一致、不会被绕过。超出上限且唯一有效的号码计入 [WpsCleanResult.rejected]。
WpsCleanResult cleanWpsNumbers(List<String> raw, {int maxNumbers = 20}) {
  final List<String> accepted = <String>[];
  final Set<String> seen = <String>{};
  int duplicated = 0;
  int rejected = 0;
  for (final String item in raw) {
    final String phone = normalizePhone(item);
    if (!isDialableNormalized(phone)) {
      rejected++;
      continue;
    }
    if (!seen.add(phone)) {
      duplicated++;
      continue;
    }
    if (accepted.length >= maxNumbers) {
      rejected++;
      continue;
    }
    accepted.add(phone);
  }
  return WpsCleanResult(
    accepted: accepted,
    duplicated: duplicated,
    rejected: rejected,
  );
}
