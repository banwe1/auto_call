import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:auto_call/services/CustomerSyncService.dart';
import 'package:auto_call/services/NumberMeta.dart';
import 'package:auto_call/viewmodels/Customer.dart';

Customer _customer({
  required int id,
  required String uid,
  String name = '张三',
  String updatedAt = '2026-12-09T10:00:00.000',
  int version = 1,
  String? deletedAt,
}) =>
    Customer()
      ..id = id
      ..name = name
      ..phone = '13800138${id.toString().padLeft(3, '0')}'
      ..tag = '客户'
      ..createdAt = DateTime(2026, 12, 1, 9)
      ..rating = 1
      ..note = jsonEncode(<String, dynamic>{
        'uid': uid,
        'version': version,
        'updatedAt': updatedAt,
        if (deletedAt != null) 'deletedAt': deletedAt,
        'type': 'A',
        'intervalDays': 30,
        'contactAt': '2026-12-01T09:00:00.000',
      });

void main() {
  test('远端更新时按 updatedAt/version 覆盖本地，并保留本地 id', () {
    final Customer local = _customer(id: 7, uid: 'u1');
    final CustomerSyncRecord remote = CustomerSyncRecord(
      uid: 'u1',
      name: '远端新名字',
      phone: '13900139000',
      tag: '微信',
      rating: 1,
      createdAt: DateTime(2026, 12, 1, 9),
      note: <String, dynamic>{'uid': 'u1', 'type': 'B'},
      version: 2,
      updatedAt: DateTime(2026, 12, 9, 11),
    );

    final SyncMergeResult result = CustomerSyncService.mergeLocalWithRemote(
        <Customer>[local],
        remote: <CustomerSyncRecord>[remote]);
    expect(result.remoteNewer, 1);
    expect(result.localNewer, 0);
    expect(result.toSave.single.id, 7);
    expect(result.toSave.single.name, '远端新名字');
    expect(NumberMeta.typeOf(result.toSave.single), 'B');
    expect(NumberMeta.uidOf(result.toSave.single), 'u1');
  });

  test('本地更新时推送本地，远端旧数据不覆盖', () {
    final Customer local = _customer(
      id: 2,
      uid: 'u2',
      updatedAt: '2026-12-09T12:00:00.000',
      version: 3,
    );
    final CustomerSyncRecord remote = CustomerSyncRecord(
      uid: 'u2',
      name: '旧名字',
      phone: '13800138002',
      tag: '客户',
      rating: 1,
      createdAt: DateTime(2026, 12, 1, 9),
      note: <String, dynamic>{'uid': 'u2'},
      version: 1,
      updatedAt: DateTime(2026, 12, 9, 10),
    );

    final SyncMergeResult result = CustomerSyncService.mergeLocalWithRemote(
        <Customer>[local],
        remote: <CustomerSyncRecord>[remote]);
    expect(result.remoteNewer, 0);
    expect(result.localNewer, 1);
    expect(result.toSave, isEmpty);
    expect(result.toPush.single.uid, 'u2');
    expect(result.toPush.single.version, 3);
  });

  test('远端新增与 tombstone 都落库', () {
    final CustomerSyncRecord added = CustomerSyncRecord(
      uid: 'u3',
      name: '新增',
      phone: '13800138003',
      tag: '客户',
      rating: 1,
      createdAt: DateTime(2026, 12, 1, 9),
      note: <String, dynamic>{'uid': 'u3'},
      version: 1,
      updatedAt: DateTime(2026, 12, 9, 10),
    );
    final CustomerSyncRecord deleted = CustomerSyncRecord(
      uid: 'u4',
      name: '已删',
      phone: '13800138004',
      tag: '客户',
      rating: 1,
      createdAt: DateTime(2026, 12, 1, 9),
      note: <String, dynamic>{'uid': 'u4'},
      version: 2,
      updatedAt: DateTime(2026, 12, 9, 12),
      deletedAt: DateTime(2026, 12, 9, 12),
    );

    final SyncMergeResult result = CustomerSyncService.mergeLocalWithRemote(
      const <Customer>[],
      remote: <CustomerSyncRecord>[added, deleted],
    );
    expect(result.toSave.length, 2);
    expect(NumberMeta.isDeleted(result.toSave.last), isTrue);
  });

  test('JSON 往返保留 note 与同步元数据', () {
    final Customer customer = _customer(id: 9, uid: 'u9');
    final CustomerSyncRecord record = CustomerSyncRecord.fromCustomer(customer);
    final CustomerSyncRecord decoded = CustomerSyncRecord.fromJson(
      jsonDecode(jsonEncode(record.toJson())) as Map<String, dynamic>,
    );
    expect(decoded.uid, 'u9');
    expect(decoded.version, 1);
    expect(decoded.note['type'], 'A');
    expect(decoded.toCustomer().name, '张三');
  });
}
