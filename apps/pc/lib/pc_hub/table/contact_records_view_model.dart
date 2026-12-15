/// 跟进记录单元格默认最多显示行数。
const int kRecordsMaxVisibleLines = 10;

/// 记录行高系数：与单元格 [TextStyle.height] 保持一致。
const double kRecordsLineHeightFactor = 1.35;

/// 一条跟进记录的视图条目。
///
/// [sourceIndex] 是它在原始 `note[groupKey]` 数组中的下标，删除时必须回传它，
/// 否则排序后的展示顺序会删错记录。
class PcRecordEntry {
  const PcRecordEntry({
    required this.sourceIndex,
    required this.item,
    required this.at,
  });

  final int sourceIndex;
  final Map<String, dynamic> item;
  final DateTime? at;
}

/// 把 note 里的原始记录转成按时间稳定排序的视图。
///
/// 规则（plan.md §20.6）：`at` 缺失/非法在升序时排最前、降序时排最后；
/// 同时间保持原数组顺序；[descending] 为 true 时最新记录在最前。
List<PcRecordEntry> buildRecordView(Object? raw, {bool descending = false}) {
  if (raw is! List) return const <PcRecordEntry>[];
  final List<PcRecordEntry> entries = <PcRecordEntry>[];
  int index = 0;
  for (final Object? item in raw) {
    final int sourceIndex = index++;
    if (item is Map) {
      final String at = '${item['at'] ?? ''}'.trim();
      final String text = '${item['text'] ?? ''}'.trim();
      if (at.isEmpty && text.isEmpty) continue;
      entries.add(
        PcRecordEntry(
          sourceIndex: sourceIndex,
          item: <String, dynamic>{'at': at, 'text': text},
          at: _parseAt(at),
        ),
      );
    } else {
      final String text = '${item ?? ''}'.trim();
      if (text.isEmpty) continue;
      entries.add(
        PcRecordEntry(
          sourceIndex: sourceIndex,
          item: <String, dynamic>{'at': '', 'text': text},
          at: null,
        ),
      );
    }
  }
  entries.sort((PcRecordEntry a, PcRecordEntry b) {
    final DateTime? atA = a.at;
    final DateTime? atB = b.at;
    final int sourceOrder = descending
        ? b.sourceIndex.compareTo(a.sourceIndex)
        : a.sourceIndex.compareTo(b.sourceIndex);
    if (atA == null && atB == null) return sourceOrder;
    if (atA == null) return descending ? 1 : -1;
    if (atB == null) return descending ? -1 : 1;
    final int byTime = atA.compareTo(atB);
    if (byTime != 0) return descending ? -byTime : byTime;
    return sourceOrder;
  });
  return entries;
}

/// 时间最新的记录；乱序导入后摘要也能显示真正最新一条。
PcRecordEntry? latestRecordEntry(Object? raw) {
  final List<PcRecordEntry> entries = buildRecordView(raw, descending: true);
  return entries.isEmpty ? null : entries.first;
}

/// 记录单元格最大可视高度（字号 × 行高 × 最大行数）。
double recordsViewportMaxHeight(
  double fontSize, {
  int maxLines = kRecordsMaxVisibleLines,
}) {
  return fontSize * kRecordsLineHeightFactor * maxLines;
}

/// 内容是否超出视口：用 `maxScrollExtent` 判断（>0.5 才认为溢出）。
bool recordHasOverflow({
  required double contentHeight,
  required double viewportHeight,
}) {
  return contentHeight - viewportHeight > 0.5;
}

DateTime? _parseAt(String text) {
  if (text.isEmpty) return null;
  final DateTime? direct = DateTime.tryParse(text);
  if (direct != null) return direct;
  final RegExpMatch? match = RegExp(
    r'^(\d{4})[/-](\d{1,2})[/-](\d{1,2})(?:[ T](\d{1,2}):(\d{1,2})(?::(\d{1,2}))?)?$',
  ).firstMatch(text);
  if (match == null) return null;
  final int? year = int.tryParse(match.group(1)!);
  final int? month = int.tryParse(match.group(2)!);
  final int? day = int.tryParse(match.group(3)!);
  if (year == null || month == null || day == null) return null;
  final int hour = int.tryParse(match.group(4) ?? '0') ?? 0;
  final int minute = int.tryParse(match.group(5) ?? '0') ?? 0;
  final int second = int.tryParse(match.group(6) ?? '0') ?? 0;
  return DateTime(year, month, day, hour, minute, second);
}
