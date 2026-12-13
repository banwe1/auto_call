import 'dart:convert';

import 'package:auto_call/services/BatchService.dart';
import 'package:auto_call/services/CustomerSyncService.dart';
import 'package:auto_call/services/PcHubClient.dart';
import 'package:auto_call/services/PcHubManualSync.dart';
import 'package:auto_call/viewmodels/Customer.dart';
import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _recordJson({
  String uid = 'u1',
  String name = '张三',
  int version = 1,
  String updatedAt = '2026-12-09T00:00:00.000Z',
}) =>
    <String, dynamic>{
      'uid': uid,
      'name': name,
      'phone': '13800000000',
      'tag': '客户',
      'rating': 1,
      'createdAt': '2026-12-01T00:00:00.000Z',
      'note': <String, dynamic>{},
      'version': version,
      'updatedAt': updatedAt,
    };

class _FakeGateway implements PcHubGateway {
  _FakeGateway(
      {this.remote = const <CustomerSyncRecord>[], PcHubPushResult? push})
      : pushResult = push ??
            const PcHubPushResult(
              adopt: <CustomerSyncRecord>[],
              savedCount: 0,
            );

  final List<CustomerSyncRecord> remote;
  final PcHubPushResult pushResult;
  final List<List<CustomerSyncRecord>> pushed = <List<CustomerSyncRecord>>[];
  DateTime? lastSince;

  @override
  Uri get baseUri => Uri.parse('https://pchub.example.com');

  @override
  Future<Map<String, dynamic>> health() async => <String, dynamic>{};

  @override
  Future<String> pair(String pairingCode, {String? discoveryToken}) async =>
      'token';

  @override
  Future<PcHubChanges> fetchChanges({DateTime? since}) async {
    lastSince = since;
    return PcHubChanges(records: remote);
  }

  @override
  Future<PcHubPushResult> push(List<CustomerSyncRecord> records) async {
    pushed.add(records);
    return pushResult;
  }
}

Customer _customer({
  required String uid,
  required int version,
  required DateTime updatedAt,
  String name = '本地客户',
}) {
  return Customer()
    ..name = name
    ..phone = '13900000000'
    ..tag = '客户'
    ..rating = 1
    ..createdAt = DateTime.utc(2026, 1, 1)
    ..note = jsonEncode(<String, dynamic>{
      'uid': uid,
      'version': version,
      'updatedAt': updatedAt.toIso8601String(),
    });
}

void main() {
  test('从未同步过：所有记录都计入待上传', () async {
    final PcHubManualSync manual = PcHubManualSync(
      clientBuilder: () async => null,
      loadAll: () async => <Customer>[
        _customer(uid: 'a', version: 1, updatedAt: DateTime.utc(2026, 12, 9)),
        _customer(uid: 'b', version: 1, updatedAt: DateTime.utc(2026, 12, 8)),
      ],
      saveAll: (List<Customer> list) async {},
      lastSyncedAt: () async => null,
    );

    expect(await manual.pendingUploadCount(), 2);
  });

  test('只有晚于上次同步时间的记录才算待上传', () async {
    final DateTime since = DateTime.utc(2026, 12, 5);
    final PcHubManualSync manual = PcHubManualSync(
      clientBuilder: () async => null,
      loadAll: () async => <Customer>[
        _customer(uid: 'a', version: 1, updatedAt: DateTime.utc(2026, 12, 9)),
        _customer(uid: 'b', version: 1, updatedAt: DateTime.utc(2026, 12, 1)),
      ],
      saveAll: (List<Customer> list) async {},
      lastSyncedAt: () async => since,
    );

    expect(await manual.pendingUploadCount(), 1);
  });

  test('上传只推送较新记录，并把服务器回填落库', () async {
    final DateTime since = DateTime.utc(2026, 12, 5);
    final _FakeGateway gateway = _FakeGateway(
      push: PcHubPushResult(
        adopt: <CustomerSyncRecord>[
          CustomerSyncRecord.fromJson(
            _recordJson(uid: 'a', name: '服务器更新', version: 5),
          ),
        ],
        savedCount: 1,
        ackedUids: <String>{'a'},
      ),
    );
    final List<Customer> saved = <Customer>[];
    bool changed = false;
    final PcHubManualSync manual = PcHubManualSync(
      clientBuilder: () async => gateway,
      loadAll: () async => <Customer>[
        _customer(uid: 'a', version: 1, updatedAt: DateTime.utc(2026, 12, 9)),
        _customer(uid: 'b', version: 1, updatedAt: DateTime.utc(2026, 12, 1)),
      ],
      saveAll: (List<Customer> list) async => saved.addAll(list),
      lastSyncedAt: () async => since,
      onChanged: () async => changed = true,
    );

    final PcHubManualSyncResult result = await manual.upload();

    expect(result.pushed, 1);
    expect(result.pulled, 1);
    expect(gateway.pushed.single.single.uid, 'a');
    expect(saved.single.name, '服务器更新');
    expect(changed, isTrue);
  });

  test('拉取把远端较新记录写回本地', () async {
    final _FakeGateway gateway = _FakeGateway(
      remote: <CustomerSyncRecord>[
        CustomerSyncRecord.fromJson(_recordJson(uid: 'z', name: '远端客户')),
      ],
    );
    final List<Customer> saved = <Customer>[];
    final PcHubManualSync manual = PcHubManualSync(
      clientBuilder: () async => gateway,
      loadAll: () async => <Customer>[],
      saveAll: (List<Customer> list) async => saved.addAll(list),
      lastSyncedAt: () async => DateTime.utc(2026, 12, 1),
    );

    final PcHubManualSyncResult result = await manual.pull();

    expect(result.pulled, 1);
    expect(result.pushed, 0);
    expect(saved.single.name, '远端客户');
    expect(gateway.pushed, isEmpty);
  });

  test('远端无变更时拉取返回 0', () async {
    final _FakeGateway gateway = _FakeGateway();
    final PcHubManualSync manual = PcHubManualSync(
      clientBuilder: () async => gateway,
      loadAll: () async => <Customer>[],
      saveAll: (List<Customer> list) async {},
      lastSyncedAt: () async => DateTime.utc(2026, 12, 1),
    );

    final PcHubManualSyncResult result = await manual.pull();

    expect(result.pulled, 0);
  });

  test('未配对时上传抛出明确异常', () async {
    final PcHubManualSync manual = PcHubManualSync(
      clientBuilder: () async => null,
      loadAll: () async => <Customer>[],
      saveAll: (List<Customer> list) async {},
    );

    expect(manual.upload, throwsA(isA<PcHubException>()));
    expect(manual.pull, throwsA(isA<PcHubException>()));
  });

  group('批次独立通道', () {
    DialBatch batch(String id, {int version = 1, DateTime? updatedAt}) =>
        DialBatch(
          id: id,
          name: '批次$id',
          createdAt: DateTime.utc(2026, 10, 1),
          total: 3,
          version: version,
          updatedAt: updatedAt ?? DateTime.utc(2026, 10, 2),
        );

    test('待上传计数包含批次增量', () async {
      final PcHubManualSync manual = PcHubManualSync(
        clientBuilder: () async => null,
        loadAll: () async => <Customer>[],
        saveAll: (List<Customer> _) async {},
        lastSyncedAt: () async => DateTime.utc(2026, 10, 5),
        loadBatches: () async => <DialBatch>[
          batch('old', updatedAt: DateTime.utc(2026, 10, 1)),
          batch('new', updatedAt: DateTime.utc(2026, 10, 9)),
        ],
      );

      expect(await manual.pendingUploadCount(), 1);
    });

    test('上传把较新批次推给 PC 并合并回填', () async {
      final _FakeBatchGateway gateway = _FakeBatchGateway(
        adoptBatches: <CallBatch>[
          CallBatch(
            recordId: 'b1',
            name: 'PC 版本',
            createdAt: DateTime.utc(2026, 10, 1),
            updatedAt: DateTime.utc(2026, 10, 9),
            version: 4,
          ),
        ],
      );
      final List<DialBatch> merged = <DialBatch>[];
      final PcHubManualSync manual = PcHubManualSync(
        clientBuilder: () async => gateway,
        loadAll: () async => <Customer>[],
        saveAll: (List<Customer> _) async {},
        lastSyncedAt: () async => DateTime.utc(2026, 10, 5),
        loadBatches: () async => <DialBatch>[
          batch('b1', updatedAt: DateTime.utc(2026, 10, 8)),
        ],
        mergeBatches: (List<DialBatch> list) async => merged.addAll(list),
      );

      final PcHubManualSyncResult result = await manual.upload();

      expect(result.batchesPushed, 1);
      expect(gateway.pushedBatches.single.single.recordId, 'b1');
      expect(merged.single.name, 'PC 版本');
    });

    test('拉取合并远端批次', () async {
      final _FakeBatchGateway gateway = _FakeBatchGateway(
        remoteBatches: <CallBatch>[
          CallBatch(
            recordId: 'b2',
            name: '远端批次',
            createdAt: DateTime.utc(2026, 10, 1),
            updatedAt: DateTime.utc(2026, 10, 7),
            version: 2,
          ),
        ],
      );
      final List<DialBatch> merged = <DialBatch>[];
      final PcHubManualSync manual = PcHubManualSync(
        clientBuilder: () async => gateway,
        loadAll: () async => <Customer>[],
        saveAll: (List<Customer> _) async {},
        lastSyncedAt: () async => DateTime.utc(2026, 10, 5),
        loadBatches: () async => <DialBatch>[],
        mergeBatches: (List<DialBatch> list) async => merged.addAll(list),
      );

      final PcHubManualSyncResult result = await manual.pull();

      expect(result.batchesPulled, 1);
      expect(merged.single.id, 'b2');
    });
  });
}

class _FakeBatchGateway implements PcHubGateway, PcHubBatchGateway {
  _FakeBatchGateway({
    this.remoteBatches = const <CallBatch>[],
    this.adoptBatches = const <CallBatch>[],
  });

  final List<CallBatch> remoteBatches;
  final List<CallBatch> adoptBatches;
  final List<List<CallBatch>> pushedBatches = <List<CallBatch>>[];

  @override
  Uri get baseUri => Uri.parse('https://pchub.example.com');

  @override
  Future<Map<String, dynamic>> health() async => <String, dynamic>{};

  @override
  Future<String> pair(String pairingCode, {String? discoveryToken}) async =>
      'token';

  @override
  Future<PcHubChanges> fetchChanges({DateTime? since}) async =>
      const PcHubChanges(records: <CustomerSyncRecord>[]);

  @override
  Future<PcHubPushResult> push(List<CustomerSyncRecord> records) async =>
      const PcHubPushResult(adopt: <CustomerSyncRecord>[], savedCount: 0);

  @override
  Future<PcHubBatchPushResult> pushBatches(List<CallBatch> batches) async {
    pushedBatches.add(batches);
    return PcHubBatchPushResult(
      savedCount: batches.length,
      ackedIds: batches.map((CallBatch b) => b.recordId).toSet(),
      adopt: adoptBatches,
    );
  }

  @override
  Future<PcHubBatchChanges> fetchBatchChanges({DateTime? since}) async =>
      PcHubBatchChanges(batches: remoteBatches);
}
