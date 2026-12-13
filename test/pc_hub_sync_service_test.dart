import 'dart:convert';

import 'package:auto_call/services/CustomerSyncService.dart';
import 'package:auto_call/services/PcHubClient.dart';
import 'package:auto_call/services/PcHubSyncService.dart';
import 'package:auto_call/viewmodels/Customer.dart';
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
  _FakeGateway({
    this.remote = const <CustomerSyncRecord>[],
    PcHubPushResult? adoptResult,
  }) : pushResult = adoptResult ??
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
  test('拉取远端新记录并写回本地', () async {
    final _FakeGateway gateway = _FakeGateway(
      remote: <CustomerSyncRecord>[
        CustomerSyncRecord.fromJson(_recordJson(uid: 'b', name: '远端客户')),
      ],
    );
    final List<Customer> saved = <Customer>[];
    final PcHubSyncService service = PcHubSyncService(
      gateway: gateway,
      loadAll: () async => <Customer>[],
      saveAll: (List<Customer> list) async => saved.addAll(list),
    );

    final PcHubSyncOutcome outcome = await service.sync();

    expect(outcome.pulled, 1);
    expect(outcome.pushed, 0);
    expect(saved.single.name, '远端客户');
    expect(gateway.pushed, isEmpty);
  });

  test('本地新记录会被推送', () async {
    final _FakeGateway gateway = _FakeGateway();
    final List<Customer> local = <Customer>[
      _customer(uid: 'c', version: 1, updatedAt: DateTime.utc(2026, 12, 9)),
    ];
    final PcHubSyncService service = PcHubSyncService(
      gateway: gateway,
      loadAll: () async => local,
      saveAll: (List<Customer> list) async {},
    );

    final PcHubSyncOutcome outcome = await service.sync();

    expect(outcome.pushed, 1);
    expect(outcome.pulled, 0);
    expect(gateway.pushed.single.single.uid, 'c');
  });

  test('推送后把服务器较新记录回填本地', () async {
    final _FakeGateway gateway = _FakeGateway(
      adoptResult: PcHubPushResult(
        adopt: <CustomerSyncRecord>[
          CustomerSyncRecord.fromJson(
            _recordJson(uid: 'c', name: '服务器更新', version: 5),
          ),
        ],
        savedCount: 0,
      ),
    );
    final List<Customer> local = <Customer>[
      _customer(uid: 'c', version: 1, updatedAt: DateTime.utc(2026, 12, 9)),
    ];
    final List<Customer> saved = <Customer>[];
    final PcHubSyncService service = PcHubSyncService(
      gateway: gateway,
      loadAll: () async => local,
      saveAll: (List<Customer> list) async => saved.addAll(list),
    );

    final PcHubSyncOutcome outcome = await service.sync();

    expect(outcome.pushed, 1);
    expect(outcome.pulled, 1);
    expect(saved.single.name, '服务器更新');
  });

  test('since 会原样传给远端', () async {
    final _FakeGateway gateway = _FakeGateway();
    final DateTime since = DateTime.utc(2026, 12, 1, 8, 30);
    final PcHubSyncService service = PcHubSyncService(
      gateway: gateway,
      loadAll: () async => <Customer>[],
      saveAll: (List<Customer> list) async {},
    );

    await service.sync(since: since);

    expect(gateway.lastSince, since);
  });

  test('缺少 UID 的旧数据会补齐并落库', () async {
    final _FakeGateway gateway = _FakeGateway();
    final Customer legacy = Customer()
      ..name = '老数据'
      ..phone = '13700000000'
      ..tag = '客户'
      ..rating = 1
      ..createdAt = DateTime.utc(2026, 1, 1)
      ..note = jsonEncode(<String, dynamic>{'batchId': 'b1'});
    final List<Customer> saved = <Customer>[];
    final PcHubSyncService service = PcHubSyncService(
      gateway: gateway,
      loadAll: () async => <Customer>[legacy],
      saveAll: (List<Customer> list) async => saved.addAll(list),
    );

    await service.sync();

    expect(saved, isNotEmpty);
    final Map<String, dynamic> note =
        jsonDecode(saved.first.note ?? '{}') as Map<String, dynamic>;
    expect((note['uid'] as String).isNotEmpty, isTrue);
    expect(gateway.pushed.single.single.uid, note['uid']);
  });
}
