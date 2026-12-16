import 'dart:typed_data';

import 'package:sqlite3/sqlite3.dart';

/// 统一的 SQLCipher 开库入口：设置原始密钥并套用连接级 PRAGMA。
///
/// `PRAGMA key` 必须是打开连接后的**第一条**语句，且在任何读写之前执行。
class PcDbOpener {
  /// 把 32 字节原始密钥转成 SQLCipher 可用的字面量：`x'<hex>'`。
  static String rawKeyLiteral(Uint8List key) {
    final StringBuffer hex = StringBuffer();
    for (final int b in key) {
      hex.write((b & 0xff).toRadixString(16).padLeft(2, '0'));
    }
    return "x'${hex.toString()}'";
  }

  /// 打开数据库并应用密钥（原始密钥，不再走 SQLCipher 自身的口令派生）。
  static Database openWithKey(String path, Uint8List key) {
    final Database db = sqlite3.open(path);
    try {
      db.execute('PRAGMA key = "${rawKeyLiteral(key)}"');
      db.execute('PRAGMA cipher_memory_security = ON');
      return db;
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  /// 连接级 PRAGMA（与既有明文实现保持一致）。
  static void applyConnectionPragmas(Database db) {
    db.execute('PRAGMA journal_mode=WAL');
    db.execute('PRAGMA synchronous=NORMAL');
    db.execute('PRAGMA foreign_keys=ON');
    db.execute('PRAGMA busy_timeout=5000');
  }
}
