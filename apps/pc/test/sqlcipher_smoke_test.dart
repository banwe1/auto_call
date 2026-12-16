import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

/// M0.5 冒烟验证：确认 package:sqlite3 的构建钩子确实用上了 SQLCipher。
///
/// 关键点：hook-topic 文档提示 native asset 加载失败时会“静默回退”到系统 SQLite，
/// 因此必须用 PRAGMA cipher_version 自检；普通 SQLite 该 PRAGMA 返回空。
void main() {
  test('SQLCipher 二进制已加载并能读取 cipher_version', () {
    final Database db = sqlite3.openInMemory();
    try {
      db.execute("PRAGMA key = 'm0.5-smoke';");
      final ResultSet rows = db.select('PRAGMA cipher_version;');
      final Object? version = rows.isEmpty ? null : rows.first.values.first;
      // ignore: avoid_print
      print('cipher_version = $version');
      expect(version, isNotNull);
      expect('$version'.trim(), isNotEmpty);
    } finally {
      db.close();
    }
  });
}
