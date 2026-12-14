import 'package:auto_call_pc/pc_hub/import/pc_call_log_parser.dart';
import 'package:auto_call_pc/pc_hub/import/pc_csv_reader.dart';
import 'package:auto_call_pc/pc_hub/import/pc_date_parser.dart';
import 'package:auto_call_pc/pc_hub/import/pc_followup_parser.dart';
import 'package:auto_call_pc/pc_hub/import/pc_phone_normalizer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PcDateParser', () {
    test('标准与斜杠/点/中文日期', () {
      expect(PcDateParser.parse('2026-12-13'), DateTime(2026, 12, 13));
      expect(
        PcDateParser.parse('2026/12/8 09:30'),
        DateTime(2026, 12, 8, 9, 30),
      );
      expect(PcDateParser.parse('2026.12.8'), DateTime(2026, 12, 8));
      expect(PcDateParser.parse('2026年12月8日'), DateTime(2026, 12, 8));
    });

    test('月末截断 2026.2.30 → 2026-02-28', () {
      expect(PcDateParser.parse('2026.2.30'), DateTime(2026, 2, 28));
    });

    test('无年份按基准日推断（未来回退上一年）', () {
      final DateTime base = DateTime(2026, 12, 14);
      expect(
        PcDateParser.parse('12/29', baseDate: base),
        DateTime(2025, 12, 29),
      );
      expect(
        PcDateParser.parse('12/08', baseDate: base),
        DateTime(2026, 12, 8),
      );
    });

    test('无法识别返回 null，formatDate 补零', () {
      expect(PcDateParser.parse('不是日期'), isNull);
      expect(PcDateParser.formatDate(DateTime(2026, 1, 5)), '2026-01-05');
    });
  });

  group('PcPhoneNormalizer', () {
    test('去空格/横线/+86/0086 前缀', () {
      expect(PcPhoneNormalizer.normalize('138 0013 8000'), '13800138000');
      expect(PcPhoneNormalizer.normalize('+86 13800138000'), '13800138000');
      expect(PcPhoneNormalizer.normalize('0086 13900139000'), '13900139000');
      expect(PcPhoneNormalizer.normalize('138-0013-8000'), '13800138000');
    });

    test('非法/过短返回 null', () {
      expect(PcPhoneNormalizer.normalize('abc'), isNull);
      expect(PcPhoneNormalizer.normalize('123'), isNull);
    });

    test('固话仅在 allowLandline 下通过', () {
      expect(PcPhoneNormalizer.normalize('01012345678'), isNull);
      expect(
        PcPhoneNormalizer.normalize('010-12345678', allowLandline: true),
        '01012345678',
      );
    });
  });

  group('PcCallLogParser', () {
    test('25 字符固定行：接通', () {
      final PcCallLogLine? line = PcCallLogParser.parseLine(
        '2026-12-13-09:30-00/05/42',
      );
      expect(line, isNotNull);
      expect(line!.dialedAt, DateTime(2026, 12, 13, 9, 30));
      expect(line.durationSec, 342);
      expect(line.connected, isTrue);
    });

    test('未接 00/00/00 → 计次不计分', () {
      final PcCallLogLine? line = PcCallLogParser.parseLine(
        '2026-12-13-09:30-00/00/00',
      );
      expect(line!.durationSec, 0);
      expect(line.connected, isFalse);
    });

    test('兼容空格时间；formatLine 往返', () {
      expect(
        PcCallLogParser.parseLine('2026-12-13 09:30:00')!.connected,
        isTrue,
      );
      const String raw = '2026-12-13-09:30-00/05/42';
      expect(PcCallLogParser.formatLine(PcCallLogParser.parseLine(raw)!), raw);
    });

    test('坏行忽略、块解析', () {
      expect(PcCallLogParser.parseLine('not a call'), isNull);
      final List<PcCallLogLine> block = PcCallLogParser.parseBlock(
        '2026-12-13-09:30-00/05/42\n坏行\n2026-12-14-10:00-00/00/00',
      );
      expect(block.length, 2);
    });
  });

  group('PcFollowUpParser', () {
    test('导出格式 yyyy/MM/dd：内容', () {
      final PcFollowUpParseResult r = PcFollowUpParser.parse('2026/12/08：电话沟通');
      expect(r.records.length, 1);
      expect(r.records.first['text'], '电话沟通');
      expect(
        (r.records.first['at'] as String).startsWith('2026-12-08'),
        isTrue,
      );
    });

    test('多行按时间稳定升序', () {
      final PcFollowUpParseResult r = PcFollowUpParser.parse(
        '2026/12/10：b\n2026/12/08：a',
      );
      expect(
        r.records.map((Map<String, dynamic> e) => e['text']).toList(),
        <String>['a', 'b'],
      );
    });

    test('全角标点归一', () {
      final PcFollowUpParseResult r = PcFollowUpParser.parse('２０２６／１２／０８：全角');
      expect(r.records.single['text'], '全角');
    });

    test('无年份推断 + 月末截断', () {
      final PcFollowUpParseResult r = PcFollowUpParser.parse(
        '12/29：内容\n2026/2/30：月末',
        baseDate: DateTime(2026, 12, 14),
      );
      expect(r.autoFilledYearCount, 1);
      final Map<String, dynamic> first = r.records.firstWhere(
        (Map<String, dynamic> e) => e['text'] == '内容',
      );
      expect((first['at'] as String).startsWith('2025-12-29'), isTrue);
      final Map<String, dynamic> last = r.records.firstWhere(
        (Map<String, dynamic> e) => e['text'] == '月末',
      );
      expect((last['at'] as String).startsWith('2026-02-28'), isTrue);
    });

    test('无日期用基准日补全', () {
      final PcFollowUpParseResult r = PcFollowUpParser.parse(
        '随手记一笔',
        baseDate: DateTime(2026, 12, 14),
      );
      expect(r.autoFilledDateCount, 1);
      expect(
        (r.records.single['at'] as String).startsWith('2026-12-14'),
        isTrue,
      );
    });

    test('解析→编码→再解析幂等', () {
      const String text = '2026/12/08：a\n2026/12/10：b';
      final List<Map<String, dynamic>> first = PcFollowUpParser.parse(text)
          .records;
      final List<Map<String, dynamic>> second = PcFollowUpParser.parse(
        PcFollowUpParser.encode(first),
      ).records;
      expect(second.length, first.length);
      expect(
        second.map((Map<String, dynamic> e) => e['text']).toList(),
        first.map((Map<String, dynamic> e) => e['text']).toList(),
      );
      expect(
        second.map((Map<String, dynamic> e) => e['at']).toList(),
        first.map((Map<String, dynamic> e) => e['at']).toList(),
      );
    });

    test('有日期但空内容被丢弃并计数', () {
      final PcFollowUpParseResult r = PcFollowUpParser.parse('2026/12/08：');
      expect(r.records, isEmpty);
      expect(r.unparsedLineCount, 1);
    });
  });

  group('PcCsvReader', () {
    test('基础行列', () {
      expect(PcCsvReader.parse('a,b,c\n1,2,3'), <List<String>>[
        <String>['a', 'b', 'c'],
        <String>['1', '2', '3'],
      ]);
    });

    test('引号内逗号与换行、转义双引号', () {
      expect(PcCsvReader.parse('"a,b",c'), <List<String>>[
        <String>['a,b', 'c'],
      ]);
      expect(PcCsvReader.parse('"x\ny",z'), <List<String>>[
        <String>['x\ny', 'z'],
      ]);
      expect(PcCsvReader.parse('"he said ""hi""",y'), <List<String>>[
        <String>['he said "hi"', 'y'],
      ]);
    });

    test('CRLF 与 BOM', () {
      expect(PcCsvReader.parse('\uFEFFa,b\r\n1,2'), <List<String>>[
        <String>['a', 'b'],
        <String>['1', '2'],
      ]);
    });
  });
}
