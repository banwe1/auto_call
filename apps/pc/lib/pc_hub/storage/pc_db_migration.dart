import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

/// 明文库 → 加密库的一次性处理（[增量 14] D2/D3）。
///
/// 当前**没有真实使用数据**，故不做逐表迁移：若目标位置已是“明文 SQLite 库”，
/// 仅把它改名为 `.plaintext-<时间>.bak` 保留副本，随后由加密流程新建加密库。
class PcDbMigration {
  /// 若 [dbPath] 是明文库，则改名保留并返回备份路径；否则返回 null（无需处理）。
  ///
  /// 判定方式：不带密钥只读打开并读 `sqlite_master` —— 成功即明文；
  /// 加密库不带密钥会报“file is not a database”，据此判定为已加密并跳过。
  static String? backupPlaintextIfNeeded(String dbPath) {
    final File dbFile = File(dbPath);
    if (!dbFile.existsSync()) return null;
    if (dbFile.lengthSync() == 0) return null;

    bool plaintext;
    Database? probe;
    try {
      probe = sqlite3.open(dbPath, mode: OpenMode.readOnly);
      probe.select('SELECT count(*) FROM sqlite_master');
      plaintext = true;
    } catch (_) {
      plaintext = false;
    } finally {
      probe?.close();
    }
    if (!plaintext) return null;

    final String stamp = DateTime.now()
        .toUtc()
        .toIso8601String()
        .replaceAll(':', '-')
        .replaceAll('.', '-');
    final String target = '$dbPath.plaintext-$stamp.bak';
    for (final String suffix in <String>['', '-wal', '-shm']) {
      final File f = File('$dbPath$suffix');
      if (f.existsSync()) {
        try {
          f.renameSync('$target$suffix');
        } catch (_) {
          // 改名失败不阻塞：后续加密打开会因明文格式报错并被上层提示。
        }
      }
    }
    return target;
  }
}
