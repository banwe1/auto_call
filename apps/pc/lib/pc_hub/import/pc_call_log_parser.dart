import 'pc_text_utils.dart';

/// 一条通话记录（由 X/Y/Z 文本行解析而来）。
class PcCallLogLine {
  const PcCallLogLine({
    required this.dialedAt,
    required this.durationSec,
    required this.connected,
    required this.raw,
  });

  final DateTime dialedAt;
  final int durationSec;

  /// 是否接通：时长 > 0 视为接通；未接 `00/00/00` 为 false（计次不计分）。
  final bool connected;
  final String raw;
}

/// X/Y/Z 通话记录文本解析。
///
/// 主格式（25 字符）：`yyyy-MM-dd-HH:mm-HH/mm/ss`
///   例 `2026-12-13-09:30-00/05/42` → 拨出 2026-12-13 09:30，通话 5 分 42 秒。
///   未接 `...-00/00/00` → 0 秒，`connected=false`。
/// 兼容：`yyyy-MM-dd HH:mm(:ss)` → 仅拨出时间，按已接、时长 0 处理。
class PcCallLogParser {
  PcCallLogParser._();

  static final RegExp _fixed = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})-(\d{2}):(\d{2})-(\d{2})/(\d{2})/(\d{2})$',
  );
  static final RegExp _alt = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})[ T](\d{2}):(\d{2})(?::(\d{2}))?$',
  );

  /// 解析单行；无法识别返回 null。
  static PcCallLogLine? parseLine(String input) {
    final String s = PcTextUtils.toHalfWidth(input);
    if (s.isEmpty) return null;

    final RegExpMatch? fixed = _fixed.firstMatch(s);
    if (fixed != null) {
      final int y = int.parse(fixed.group(1)!);
      final int mo = int.parse(fixed.group(2)!);
      final int d = int.parse(fixed.group(3)!);
      final int h = int.parse(fixed.group(4)!);
      final int mi = int.parse(fixed.group(5)!);
      if (!_valid(y, mo, d, h, mi)) return null;
      final int durationSec =
          int.parse(fixed.group(6)!) * 3600 +
          int.parse(fixed.group(7)!) * 60 +
          int.parse(fixed.group(8)!);
      return PcCallLogLine(
        dialedAt: DateTime(y, mo, d, h, mi),
        durationSec: durationSec,
        connected: durationSec > 0,
        raw: s,
      );
    }

    final RegExpMatch? alt = _alt.firstMatch(s);
    if (alt != null) {
      final int y = int.parse(alt.group(1)!);
      final int mo = int.parse(alt.group(2)!);
      final int d = int.parse(alt.group(3)!);
      final int h = int.parse(alt.group(4)!);
      final int mi = int.parse(alt.group(5)!);
      final int se = int.tryParse(alt.group(6) ?? '') ?? 0;
      if (!_valid(y, mo, d, h, mi)) return null;
      return PcCallLogLine(
        dialedAt: DateTime(y, mo, d, h, mi, se),
        durationSec: 0,
        connected: true,
        raw: s,
      );
    }
    return null;
  }

  /// 解析整块文本（多行）；坏行忽略。
  static List<PcCallLogLine> parseBlock(String input) {
    final List<PcCallLogLine> out = <PcCallLogLine>[];
    for (final String raw in input.split(RegExp(r'\r\n|\r|\n'))) {
      final PcCallLogLine? line = parseLine(raw);
      if (line != null) out.add(line);
    }
    return out;
  }

  /// 反向输出为固定 25 字符行（便于写入 note.callLogN）。
  static String formatLine(PcCallLogLine line) {
    String two(int n) => n.toString().padLeft(2, '0');
    final DateTime d = line.dialedAt;
    final int h = line.durationSec ~/ 3600;
    final int m = (line.durationSec % 3600) ~/ 60;
    final int s = line.durationSec % 60;
    return '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}-'
        '${two(d.hour)}:${two(d.minute)}-${two(h)}/${two(m)}/${two(s)}';
  }

  static bool _valid(int y, int mo, int d, int h, int mi) {
    if (mo < 1 || mo > 12 || d < 1 || h < 0 || h > 23 || mi < 0 || mi > 59) {
      return false;
    }
    return d <= DateTime(y, mo + 1, 0).day;
  }
}
