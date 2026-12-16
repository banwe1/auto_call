import 'dart:io';
import 'dart:typed_data';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/storage/pc_db_migration.dart';
import 'package:auto_call_pc/pc_hub/storage/pc_hub_sqlite_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

CustomerContact _contact(String uid) {
  final DateTime now = DateTime.utc(2026, 1, 1);
  return CustomerContact.fromJson(<String, dynamic>{
    'uid': uid,
    'name': '张三',
    'phone': '13800000000',
    'phone2': null,
    'tag': '默认',
    'rating': 0,
    'createdAt': now.toIso8601String(),
    'updatedAt': now.toIso8601String(),
    'deletedAt': null,
    'version': 1,
    'sourceDeviceId': null,
    'note': <String, dynamic>{},
  });
}

Uint8List _key() => Uint8List.fromList(List<int>.generate(32, (int i) => i));

void main() {
  test('设置密钥后：写入可读回，且无密钥无法读取（证明已加密）', () async {
    final Directory dir = Directory.systemTemp.createTempSync('sqlcipher_enc_');
    final String dbPath = '${dir.path}${Platform.pathSeparator}enc.db';
    try {
      final SqlitePcHubStorage writer = SqlitePcHubStorage.atPath(dbPath);
      writer.setDatabaseKey(_key());
      await writer.save(<CustomerContact>[_contact('u1')]);
      writer.close();

      final SqlitePcHubStorage reader = SqlitePcHubStorage.atPath(dbPath);
      reader.setDatabaseKey(_key());
      final List<CustomerContact> loaded = await reader.load();
      expect(loaded.map((CustomerContact c) => c.uid), contains('u1'));
      reader.close();

      // 不带密钥打开加密库应失败，证明数据确实被加密。
      final SqlitePcHubStorage noKey = SqlitePcHubStorage.atPath(dbPath);
      await expectLater(noKey.load(), throwsA(anything));
      noKey.close();
    } finally {
      dir.deleteSync(recursive: true);
    }
  });

  test('旧明文库改名保留为 .plaintext-*.bak，已加密库不误判', () async {
    final Directory dir = Directory.systemTemp.createTempSync('sqlcipher_mig_');
    final String dbPath = '${dir.path}${Platform.pathSeparator}m.db';
    try {
      // 造一个明文库。
      final Database plain = sqlite3.open(dbPath);
      plain.execute('CREATE TABLE t(id INTEGER)');
      plain.execute('INSERT INTO t(id) VALUES (1)');
      plain.close();

      final String? backup = PcDbMigration.backupPlaintextIfNeeded(dbPath);
      expect(backup, isNotNull);
      expect(File(dbPath).existsSync(), isFalse);
      expect(File(backup!).existsSync(), isTrue);

      // 已加密库不应被当成明文。
      final String encPath = '${dir.path}${Platform.pathSeparator}e.db';
      final SqlitePcHubStorage enc = SqlitePcHubStorage.atPath(encPath);
      enc.setDatabaseKey(_key());
      await enc.save(<CustomerContact>[_contact('e1')]);
      enc.close();
      expect(PcDbMigration.backupPlaintextIfNeeded(encPath), isNull);
    } finally {
      dir.deleteSync(recursive: true);
    }
  });
}
