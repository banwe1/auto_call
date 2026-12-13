import 'dart:math';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:test/test.dart';

void main() {
  group('DeviceIdentity', () {
    final RegExp uuidV4 = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    );

    test('generateDeviceUuidV4 生成小写 UUID v4', () {
      final String value = generateDeviceUuidV4();
      expect(uuidV4.hasMatch(value), isTrue, reason: value);
      expect(isValidDeviceUuid(value), isTrue);
    });

    test('多次生成不重复', () {
      final Set<String> values = <String>{
        for (int i = 0; i < 256; i++) generateDeviceUuidV4(),
      };
      expect(values.length, 256);
    });

    test('可注入 Random 复现同一序列', () {
      expect(
        generateDeviceUuidV4(Random(42)),
        generateDeviceUuidV4(Random(42)),
      );
    });

    test('拒绝非法 UUID', () {
      expect(isValidDeviceUuid(''), isFalse);
      expect(isValidDeviceUuid('not-a-uuid'), isFalse);
      expect(
        isValidDeviceUuid('123e4567-e89b-12d3-a456-426614174000'),
        isFalse,
        reason: '版本位不是 4',
      );
      expect(
        isValidDeviceUuid('123e4567-e89b-42d3-c456-426614174000'),
        isFalse,
        reason: '变体位非法',
      );
      expect(
        isValidDeviceUuid('123e4567e89b42d3a456426614174000'),
        isFalse,
        reason: '缺少连字符',
      );
    });

    test('接受大写 UUID v4', () {
      expect(
        isValidDeviceUuid('123E4567-E89B-42D3-A456-426614174000'),
        isTrue,
      );
    });
  });
}
