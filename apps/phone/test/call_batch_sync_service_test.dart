import 'package:auto_call/services/BatchService.dart';
import 'package:auto_call/services/CallBatchSyncService.dart';
import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  DialBatch batch({
    String id = 'b1',
    int version = 1,
    DateTime? updatedAt,
    DateTime? deletedAt,
  }) {
    return DialBatch(
      id: id,
      name: '批次',
      createdAt: DateTime.utc(2026, 10, 1),
      total: 10,
      version: version,
      updatedAt: updatedAt ?? DateTime.utc(2026, 10, 1),
      deletedAt: deletedAt,
      sourceDeviceId: 'phone-1',
    );
  }

  test('新建批次带同步元数据，编辑推进 version 与 updatedAt', () async {
    final BatchService service = BatchService();
    final DialBatch created = await service.create(name: '十月', total: 5);
    expect(created.version, 1);
    expect(created.updatedAt, created.createdAt);

    final DateTime before = created.updatedAt;
    await service.rename(created.id, '十月改');
    final DialBatch renamed = (await service.load()).single;
    expect(renamed.name, '十月改');
    expect(renamed.version, 2);
    expect(renamed.updatedAt.isBefore(before), isFalse);
  });

  test('删除写墓碑：列表隐藏但 loadAll 保留 tombstone', () async {
    final BatchService service = BatchService();
    final DialBatch created = await service.create(name: '待删', total: 1);
    await service.delete(created.id);

    expect(await service.load(), isEmpty);
    final List<DialBatch> all = await service.loadAll();
    expect(all.single.deleted, isTrue);
    expect(all.single.version, greaterThan(1));
  });

  test('mergeRemote 幂等：远端更新才覆盖，旧版本被忽略', () async {
    final BatchService service = BatchService();
    final DialBatch created = await service.create(name: '本地', total: 1);

    final DialBatch older = batch(
      id: created.id,
      version: 1,
      updatedAt: created.updatedAt.subtract(const Duration(days: 1)),
    );
    await service.mergeRemote(<DialBatch>[older]);
    expect((await service.load()).single.name, '本地');

    final DialBatch newer = batch(
      id: created.id,
      version: 9,
      updatedAt: created.updatedAt.add(const Duration(days: 1)),
    )..name = '远端';
    await service.mergeRemote(<DialBatch>[newer, batch(id: 'b9')]);
    final Map<String, DialBatch> byId = <String, DialBatch>{
      for (final DialBatch b in await service.loadAll()) b.id: b,
    };
    expect(byId[created.id]!.name, '远端');
    expect(byId[created.id]!.version, 9);
    expect(byId.containsKey('b9'), isTrue);
  });

  test('同步实体转换与增量筛选', () {
    final DialBatch local =
        batch(version: 3, updatedAt: DateTime.utc(2026, 10, 9));
    final CallBatch record = CallBatchSyncService.toRecord(local);
    expect(record.recordId, 'b1');
    expect(record.version, 3);
    expect(record.sourceDeviceId, 'phone-1');

    final DialBatch back = CallBatchSyncService.fromRecord(record);
    expect(back.id, 'b1');
    expect(back.version, 3);
    expect(back.updatedAt, local.updatedAt);

    expect(
      CallBatchSyncService.dirty(
        <DialBatch>[local],
        since: DateTime.utc(2026, 10, 8),
      ),
      hasLength(1),
    );
    expect(
      CallBatchSyncService.dirty(
        <DialBatch>[local],
        since: DateTime.utc(2026, 10, 10),
      ),
      isEmpty,
    );
    expect(CallBatchSyncService.dirty(<DialBatch>[local]), hasLength(1));
  });
}
