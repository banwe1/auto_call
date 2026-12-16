import 'package:auto_call_pc/pc_hub/wps/wps_number_cleaner.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('normalizePhone', () {
    test('去掉连字符/空格/括号等分隔符', () {
      expect(normalizePhone('138-0000-0000'), '13800000000');
      expect(normalizePhone('138 0000 0000'), '13800000000');
      expect(normalizePhone('(138)0000.0000'), '13800000000');
    });

    test('全角数字转半角', () {
      expect(normalizePhone('１３８００００００００'), '13800000000');
      expect(normalizePhone('１３８－００００－００００'), '13800000000');
    });

    test('只保留一个前导 +', () {
      expect(normalizePhone('+86 138-0000-0000'), '+8613800000000');
      expect(normalizePhone('86+13800000000'), '8613800000000');
    });

    test('空与纯符号归一为空串', () {
      expect(normalizePhone('  --  '), '');
      expect(normalizePhone(''), '');
    });
  });

  group('isDialableNormalized', () {
    test('至少 3 位数字才可拨', () {
      expect(isDialableNormalized('12'), isFalse);
      expect(isDialableNormalized('123'), isTrue);
      expect(isDialableNormalized(''), isFalse);
    });
  });

  group('cleanWpsNumbers', () {
    test('去重 + 过滤非法并统计', () {
      final WpsCleanResult result = cleanWpsNumbers(<String>[
        '13800000000',
        '138-0000-0000', // 与上同号 → duplicated
        'abc', // 非法 → rejected
        '12345678901',
      ]);
      expect(result.accepted, <String>['13800000000', '12345678901']);
      expect(result.duplicated, 1);
      expect(result.rejected, 1);
      expect(result.isEmpty, isFalse);
    });

    test('超过 20 截断前 20，溢出计入 rejected', () {
      final List<String> raw = <String>[
        for (int i = 0; i < 25; i++) '138000000${i.toString().padLeft(2, '0')}',
      ];
      final WpsCleanResult result = cleanWpsNumbers(raw, maxNumbers: 20);
      expect(result.accepted.length, 20);
      expect(result.accepted.first, '13800000000');
      expect(result.rejected, 5);
      expect(result.duplicated, 0);
    });

    test('全非法时结果为空', () {
      final WpsCleanResult result = cleanWpsNumbers(<String>['x', ' ', '']);
      expect(result.isEmpty, isTrue);
      expect(result.rejected, 3);
    });
  });
}
