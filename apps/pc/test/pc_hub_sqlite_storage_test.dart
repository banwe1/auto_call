import 'dart:io';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_storage.dart';
import 'package:auto_call_pc/pc_hub/storage/pc_hub_sqlite_storage.dart';
import 'package:flutter_test/flutter_test.dart';

CustomerContact _contact(String uid, String name) => CustomerContact(
  uid: uid,
  name: name,
  phone: '13800138000',
  tag: '客户',
  rating: 3,
  createdAt: DateTime.utc(2026, 12, 1, 9),
  updatedAt: DateTime.utc(2026, 12, 14, 9),
  version: 2,
  note: <String, dynamic>{
    'address': '上海市',
    'records': <Map<String, dynamic>>[
      <String, dynamic>{'at': '2026-12-13 10:00', 'text': '首次沟通'},
      <String, dynamic>{'at': '2026-12-14 09:00', 'text': '二次跟进'},
    ],
  },
);

void main() {
  test('SQLite：旧 JSON 迁移、跟进记录读写、增量更新与备份', () async {
    final Directory tmp = Directory.systemTemp.createTempSync(
      'autocall-sqlite-',
    );
    try {
      final File jsonFile = File(
        '${tmp.path}${Platform.pathSeparator}pc_hub_store.json',
      );
      final FilePcHubStorage json = FilePcHubStorage(jsonFile);
      await json.save(<CustomerContact>[_contact('u1', '张三')]);
      await json.saveBatches(<CallBatch>[
        const CallBatch(recordId: 'b1', name: '测试批次'),
      ]);
      await json.saveCallLogs(<CallLog>[
        CallLog(
          recordId: 'c1',
          number: '13800138000',
          dialedAt: DateTime.utc(2026, 12, 14, 10),
        ),
      ]);

      final SqlitePcHubStorage sqlite = SqlitePcHubStorage.atPath(
        '${tmp.path}${Platform.pathSeparator}autocall.db',
        legacyStoreFile: jsonFile,
      );
      final List<CustomerContact> loaded = await sqlite.load();
      expect(loaded, hasLength(1));
      expect(loaded.single.name, '张三');
      expect(loaded.single.note['address'], '上海市');
      expect((loaded.single.note['records'] as List<dynamic>), hasLength(2));
      expect((await sqlite.loadBatches()).single.name, '测试批次');
      expect((await sqlite.loadCallLogs()).single.recordId, 'c1');
      expect(await jsonFile.exists(), isFalse, reason: '迁移后旧 JSON 应改名备份');

      final CustomerContact changed = _contact('u1', '张三丰');
      await sqlite.upsertContacts(<CustomerContact>[changed]);
      final List<CustomerContact> after = await sqlite.load();
      expect(after.single.name, '张三丰');
      expect((after.single.note['records'] as List<dynamic>), hasLength(2));

      final String backup = await sqlite.backupTo(
        '${tmp.path}${Platform.pathSeparator}backup.db',
      );
      expect(File(backup).existsSync(), isTrue);
      expect(sqlite.integrityCheck(), 'ok');
      sqlite.close();
    } finally {
      tmp.deleteSync(recursive: true);
    }
  });
}
