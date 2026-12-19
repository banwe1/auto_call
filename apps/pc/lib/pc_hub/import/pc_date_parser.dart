import 'pc_text_utils.dart';

/// 日期文本解析：多种常见写法统一为 [DateTime]；`formatDate` 输出 `YYYY-MM-DD`。
///
/// 仅用于导入时的“日期语义列”（联系时间/跟进记录行首等），不做时区转换。
/// 日超过当月最后一天时按“月末截断”（例 2026.2.30 → 2026-02-28）。
class PcDateParser {
  PcDateParser._();

  static final RegExp _ymd = RegExp(
    r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})(?:\s+(\d{1,2}):(\d{1,2})(?::(\d{1,2}))?)?$',
  );
  static final RegExp _cn = RegExp(
    r'^(\d{4})年(\d{1,2})月(\d{1,2})日(?:\s*(\d{1,2}):(\d{1,2})(?::(\d{1,2}))?)?$',
  );
  static final RegExp _md = RegExp(
    r'^(\d{1,2})[-/.](\d{1,2})(?:\s+(\d{1,2}):(\d{1,2})(?::(\d{1,2}))?)?$',
  );

  /// 解析日期；无法识别返回 null。
  ///
  /// [baseDate] 用于无年份（`M/D`）时推断年份：优先用其年份，若候选日期晚于
  /// 基准日则年份减 1（“未来日期”回退到上一年）。
  static DateTime? parse(String input, {DateTime? baseDate}) {
    final String s = PcTextUtils.toHalfWidth(input);
    if (s.isEmpty) return null;

    final RegExpMatch? ymd = _ymd.firstMatch(s) ?? _cn.firstMatch(s);
    if (ymd != null) {
      return _build(
        int.parse(ymd.group(1)!),
        int.parse(ymd.group(2)!),
        int.parse(ymd.group(3)!),
        ymd.group(4),
        ymd.group(5),
        ymd.group(6),
      );
    }

    final RegExpMatch? md = _md.firstMatch(s);
    if (md != null) {
      final int month = int.parse(md.group(1)!);
      final int day = int.parse(md.group(2)!);
      final DateTime base = baseDate ?? DateTime.now();
      DateTime? candidate = _build(
        base.year,
        month,
        day,
        md.group(3),
        md.group(4),
        md.group(5),
      );
      if (candidate != null && baseDate != null) {
        final DateTime baseStart = DateTime(base.year, base.month, base.day);
        if (candidate.isAfter(baseStart)) {
          candidate = _build(
            base.year - 1,
            month,
            day,
            md.group(3),
            md.group(4),
            md.group(5),
          );
        }
      }
      return candidate;
    }

    final double? serial = double.tryParse(s);
    if (serial != null && serial > 20000 && serial < 80000) {
      return _fromExcelSerial(serial);
    }
    return DateTime.tryParse(input.trim());
  }

  /// 输出 `YYYY-MM-DD`。
  static String formatDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static DateTime _fromExcelSerial(num serial) {
    final int micros = (serial * Duration.microsecondsPerDay).round();
    return DateTime(1899, 12, 30).add(Duration(microseconds: micros));
  }

  static DateTime? _build(
    int year,
    int month,
    int day,
    String? hour,
    String? minute,
    String? second,
  ) {
    if (month < 1 || month > 12 || day < 1) return null;
    final int lastDay = DateTime(year, month + 1, 0).day;
    final int effectiveDay = day > lastDay ? lastDay : day; // 月末截断
    return DateTime(
      year,
      month,
      effectiveDay,
      int.tryParse(hour ?? '') ?? 0,
      int.tryParse(minute ?? '') ?? 0,
      int.tryParse(second ?? '') ?? 0,
    );
  }
}
