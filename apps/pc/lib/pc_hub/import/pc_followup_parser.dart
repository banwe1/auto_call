import 'pc_text_utils.dart';

/// 跟进记录解析结果。
class PcFollowUpParseResult {
  const PcFollowUpParseResult({
    required this.records,
    this.autoFilledYearCount = 0,
    this.autoFilledDateCount = 0,
    this.unparsedLineCount = 0,
  });

  final List<Map<String, dynamic>> records;

  /// 无年份、按基准日推断出年份的条目数。
  final int autoFilledYearCount;

  /// 无日期、用基准日补全的条目数。
  final int autoFilledDateCount;

  /// 有日期但内容为空、被丢弃的行数。
  final int unparsedLineCount;
}

/// `parseFollowUpRecord`：把一段跟进记录文本解析为 `{at, text}` 记录数组。
///
/// 兼容导出格式 `yyyy/MM/dd：内容` / `yyyy/MM/dd H:mm:ss：内容`，并扩展：
/// 全角标点半角化；`yyyy-MM-dd`、`yyyy.M.d`、`yyyy年M月D日`、无年份 `M/D` 等；
/// 无年份按 [baseDate] 推断年份（晚于基准日回退上一年）；无日期行用 [baseDate]
/// 当天补全（计入 autoFilledDate）；日超过当月天数按月末截断；稳定升序排序；
/// 对“解析 → [encode] → 再解析”幂等。
class PcFollowUpParser {
  PcFollowUpParser._();

  static final RegExp _iso = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})(?::(\d{2}))?(?:\.\d+)?'
    r'(?:\s*[：:，,、]\s*|\s+)(.*)$',
  );
  static final RegExp _withYear = RegExp(
    r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})(?:[ T](\d{1,2}):(\d{1,2})(?::(\d{1,2}))?)?'
    r'(?:\s*[：:，,、]\s*|\s+)(.*)$',
  );
  static final RegExp _cn = RegExp(
    r'^(\d{4})年(\d{1,2})月(\d{1,2})日\s*[：:，,]?\s*(.*)$',
  );
  static final RegExp _noYear = RegExp(
    r'^(\d{1,2})[-/.](\d{1,2})(?:[ T](\d{1,2}):(\d{1,2})(?::(\d{1,2}))?)?'
    r'(?:\s*[：:，,、]\s*|\s+)(.*)$',
  );

  static PcFollowUpParseResult parse(String input, {DateTime? baseDate}) {
    final DateTime base = baseDate ?? DateTime.now();
    final DateTime baseDay = DateTime(base.year, base.month, base.day);
    final List<Map<String, dynamic>> records = <Map<String, dynamic>>[];
    int autoYear = 0;
    int autoDate = 0;
    int unparsed = 0;

    for (final String raw in input.split(RegExp(r'\r\n|\r|\n'))) {
      final String line = PcTextUtils.toHalfWidth(raw);
      if (line.isEmpty) continue;

      DateTime? at;
      String content = '';

      final RegExpMatch? iso = _iso.firstMatch(line);
      if (iso != null) {
        at = _build(
          int.parse(iso.group(1)!),
          int.parse(iso.group(2)!),
          int.parse(iso.group(3)!),
          iso.group(4),
          iso.group(5),
          iso.group(6),
        );
        content = iso.group(7)!;
      }
      if (at == null) {
        final RegExpMatch? wy = _withYear.firstMatch(line);
        if (wy != null) {
          at = _build(
            int.parse(wy.group(1)!),
            int.parse(wy.group(2)!),
            int.parse(wy.group(3)!),
            wy.group(4),
            wy.group(5),
            wy.group(6),
          );
          content = wy.group(7)!;
        }
      }
      if (at == null) {
        final RegExpMatch? cn = _cn.firstMatch(line);
        if (cn != null) {
          at = _build(
            int.parse(cn.group(1)!),
            int.parse(cn.group(2)!),
            int.parse(cn.group(3)!),
            null,
            null,
            null,
          );
          content = cn.group(4)!;
        }
      }
      if (at == null) {
        final RegExpMatch? ny = _noYear.firstMatch(line);
        if (ny != null) {
          final int month = int.parse(ny.group(1)!);
          final int day = int.parse(ny.group(2)!);
          DateTime? cand = _build(
            base.year,
            month,
            day,
            ny.group(3),
            ny.group(4),
            ny.group(5),
          );
          if (cand != null && cand.isAfter(baseDay)) {
            cand = _build(
              base.year - 1,
              month,
              day,
              ny.group(3),
              ny.group(4),
              ny.group(5),
            );
          }
          if (cand != null) {
            at = cand;
            content = ny.group(6)!;
            autoYear++;
          }
        }
      }

      if (at == null) {
        at = baseDay; // 无日期：整行当内容，用基准日补全
        content = line;
        autoDate++;
      }

      content = content.trim();
      if (content.isEmpty) {
        unparsed++;
        continue;
      }
      records.add(<String, dynamic>{
        'at': at.toIso8601String(),
        'text': content,
      });
    }

    // 稳定排序：按 at 升序；相同 at 保持原始顺序。
    final List<int> order =
        List<int>.generate(records.length, (int i) => i);
    order.sort((int a, int b) {
      final int cmp =
          (records[a]['at'] as String).compareTo(records[b]['at'] as String);
      return cmp != 0 ? cmp : a.compareTo(b);
    });
    final List<Map<String, dynamic>> sorted = <Map<String, dynamic>>[
      for (final int i in order) records[i],
    ];

    return PcFollowUpParseResult(
      records: sorted,
      autoFilledYearCount: autoYear,
      autoFilledDateCount: autoDate,
      unparsedLineCount: unparsed,
    );
  }

  /// 编码为“每条一行 `yyyy/MM/dd：内容`”，与 `PcXlsxSheet` 导出格式一致。
  static String encode(List<Map<String, dynamic>> records) {
    final List<String> lines = <String>[];
    for (final Map<String, dynamic> item in records) {
      final String text = (item['text'] as String?)?.trim() ?? '';
      if (text.isEmpty) continue;
      final DateTime? at = DateTime.tryParse('${item['at'] ?? ''}');
      lines.add(at == null ? text : '${_ymd(at)}：$text');
    }
    return lines.join('\n');
  }

  static String _ymd(DateTime d) =>
      '${d.year}/${d.month.toString().padLeft(2, '0')}/'
      '${d.day.toString().padLeft(2, '0')}';

  static DateTime? _build(
    int year,
    int month,
    int day,
    String? hh,
    String? mm,
    String? ss,
  ) {
    if (month < 1 || month > 12 || day < 1) return null;
    final int lastDay = DateTime(year, month + 1, 0).day;
    final int effective = day > lastDay ? lastDay : day; // 月末截断
    return DateTime(
      year,
      month,
      effective,
      int.tryParse(hh ?? '') ?? 0,
      int.tryParse(mm ?? '') ?? 0,
      int.tryParse(ss ?? '') ?? 0,
    );
  }
}