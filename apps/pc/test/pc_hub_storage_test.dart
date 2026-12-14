import 'dart:io';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_storage.dart';
import 'package:flutter_test/flutter_test.dart';

CustomerContact _contact(String uid, {String name = '张三', int version = 1}) {
  return CustomerContact(
    uid: uid,
    name: name,
    phone: '13800138000',
    tag: '客户',
    rating: 1,
    createdAt: DateTime.utc(2026, 12, 1, 9),
    note: <String, dynamic>{'uid': uid, 'version': version},
    version: version,
    updatedAt: DateTime.utc(2026, 12, 9, 10),
  );
}

void main() {
  test('内存存储覆盖式保存并读回', () async {
    final InMemoryPcHubStorage storage = InMemoryPcHubStorage();
    expect(await storage.load(), isEmpty);

    await storage.save(<CustomerContact>[_contact('a'), _contact('b')]);
    final Set<String> uids = (await storage.load())
        .map((CustomerContact c) => c.uid)
        .toSet();
    expect(uids, <String>{'a', 'b'});

    await storage.save(<CustomerContact>[
      _contact('a', name: '新名字', version: 2),
    ]);
    final List<CustomerContact> after = await storage.load();
    expect(after.length, 1);
    expect(after.single.name, '新名字');
  });

  test('文件存储 JSON 落盘并读回（含 tombstone）', () async {
    final Directory dir = await Directory.systemTemp.createTemp(
      'pc_hub_store_',
    );
    addTearDown(() => dir.delete(recursive: true));
    final File file = File('${dir.path}/store.json');
    final FilePcHubStorage storage = FilePcHubStorage(file);

    expect(await storage.load(), isEmpty);

    final DateTime deletedAt = DateTime.utc(2026, 12, 9, 11);
    final CustomerContact tombstone = _contact('b')
        .copyWith(version: 2, updatedAt: deletedAt, deletedAt: deletedAt);
    await storage.save(<CustomerContact>[_contact('a'), tombstone]);
    expect(file.existsSync(), isTrue);

    final Map<String, CustomerContact> byUid = <String, CustomerContact>{
      for (final CustomerContact c in await storage.load()) c.uid: c,
    };
    expect(byUid.containsKey('a'), isTrue);
    expect(byUid['b']!.deleted, isTrue);
  });

  test('服务端启动时载入持久化记录', () async {
    final Directory dir = await Directory.systemTemp.createTemp('pc_hub_load_');
    addTearDown(() => dir.delete(recursive: true));
    final File file = File('${dir.path}/store.json');
    await FilePcHubStorage(file)
        .save(<CustomerContact>[_contact('u1'), _contact('u2')]);

    final PcHubServer server = PcHubServer(
      port: 0,
      storage: FilePcHubStorage(file),
    );
    await server.start();
    addTearDown(server.stop);
    expect(server.recordCount, 2);
    expect(server.records.length, 2);
  });

  test('文件存储批次落盘并读回（含 tombstone）', () async {
    final Directory dir = await Directory.systemTemp.createTemp(
      'pc_hub_batch_store_',
    );
    addTearDown(() => dir.delete(recursive: true));
    final FilePcHubStorage storage = FilePcHubStorage(
      File('${dir.path}/s.json'),
    );

    // 用相对当前时间：墓碑保留期是 30 天，固定日期会随时间推移变成“过期墓碑”。
    final DateTime t = DateTime.now().subtract(const Duration(days: 2));
    await storage.saveBatches(<CallBatch>[
      CallBatch(
        recordId: 'b1',
        name: '批次一',
        total: 10,
        createdAt: DateTime.utc(2026, 10, 1),
        updatedAt: DateTime.utc(2026, 10, 1),
      ),
      CallBatch(
        recordId: 'b2',
        name: '已删',
        createdAt: t,
        updatedAt: t,
        version: 2,
        deletedAt: t,
      ),
    ]);

    final Map<String, CallBatch> byId = <String, CallBatch>{
      for (final CallBatch b in await storage.loadBatches()) b.recordId: b,
    };
    expect(byId['b1']!.name, '批次一');
    expect(byId['b2']!.deleted, isTrue);

    final PcHubServer server = PcHubServer(port: 0, storage: storage);
    await server.start();
    addTearDown(server.stop);
    expect(server.batchCount, 2);
    expect(server.batches.single.recordId, 'b1');
  });

  test('文件存储通话记录落盘并读回（含作废标记）', () async {
    final Directory dir = await Directory.systemTemp.createTemp(
      'pc_hub_call_store_',
    );
    addTearDown(() => dir.delete(recursive: true));
    final FilePcHubStorage storage = FilePcHubStorage(
      File('${dir.path}/s.json'),
    );

    final DateTime base = DateTime.utc(2026, 10, 1, 9, 30);
    await storage.saveCallLogs(<CallLog>[
      CallLog(
        recordId: 'c1',
        number: '13800000000',
        dialedAt: base,
        connected: true,
        durationSec: 42,
      ),
      CallLog(
        recordId: 'c2',
        number: '13900000000',
        dialedAt: base.add(const Duration(minutes: 5)),
        voidedAt: base.add(const Duration(days: 1)),
      ),
    ]);

    final Map<String, CallLog> byId = <String, CallLog>{
      for (final CallLog c in await storage.loadCallLogs()) c.recordId: c,
    };
    expect(byId['c1']!.durationSec, 42);
    expect(byId['c1']!.voided, isFalse);
    expect(byId['c2']!.voided, isTrue);

    final PcHubServer server = PcHubServer(port: 0, storage: storage);
    await server.start();
    addTearDown(server.stop);
    expect(server.callLogCount, 2);
    // 只读快照按拨号时间倒序，最新在前。
    expect(server.callLogs.first.recordId, 'c2');
  });
}
