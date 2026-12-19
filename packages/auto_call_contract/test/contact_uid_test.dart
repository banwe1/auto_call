import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:test/test.dart';

void main() {
  group('ContactUid', () {
    final RegExp hex32 = RegExp(r'^[0-9a-f]{32}$');

    test('generate 返回 32 位小写十六进制', () {
      final String uid = ContactUid.generate();
      expect(uid.length, 32);
      expect(hex32.hasMatch(uid), isTrue, reason: uid);
    });

    test('generate 每次不同（碰撞概率可忽略）', () {
      final Set<String> batch = <String>{
        for (int i = 0; i < 64; i++) ContactUid.generate(),
      };
      expect(batch.length, 64);
    });

    test('ensure 对空值生成新 UID', () {
      final String uid = ContactUid.ensure('');
      expect(hex32.hasMatch(uid), isTrue, reason: uid);
      expect(ContactUid.ensure('   '), isNot(equals(uid)));
    });

    test('ensure 保留已有值并去掉首尾空白', () {
      expect(ContactUid.ensure('  abc123  '), 'abc123');
    });

    test('ensure 对生成值幂等', () {
      final String uid = ContactUid.generate();
      expect(ContactUid.ensure(uid), uid);
    });

    test('生成值在集合中去重后仍保持唯一', () {
      final List<String> values =
          List<String>.generate(200, (_) => ContactUid.generate());
      expect(values.toSet().length, values.length);
    });
  });
}
