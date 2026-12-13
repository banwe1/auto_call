import 'package:auto_call/services/BatchService.dart';
import 'package:auto_call/services/CustomerSyncService.dart';
import 'package:auto_call/services/PcHubClient.dart';
import 'package:auto_call/services/PcHubSyncService.dart';
import 'package:auto_call/viewmodels/Customer.dart';
import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeBatchGateway implements PcHubGateway, PcHubBatchGateway {
  _FakeBatchGateway({this.remoteBatches = const <CallBatch>[]});

  final List<CallBatch> remoteBatches;
  final List<List<CallBatch>> pushedBatches = <List<CallBatch>>[];
  DateTime? lastBatchSince;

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
      adopt: const <CallBatch>[],
    );
  }

  @override
  Future<PcHubBatchChanges> fetchBatchChanges({DateTime? since}) async {
    lastBatchSince = since;
    return PcHubBatchChanges(batches: remoteBatches);
  }
}

DialBatch _batch(String id, {int version = 1, DateTime? updatedAt}) =>
    DialBatch(
      id: id,
      name: '批次$id',
      createdAt: DateTime.utc(2026, 10, 1),
      total: 5,
      version: version,
      updatedAt: updatedAt ?? DateTime.utc(2026, 10, 2),
    );

void main() {
  test('sync 走独立批次通道：推送本地增量并合并远端批次', () async {
    final _FakeBatchGateway gateway = _FakeBatchGateway(
      remoteBatches: <CallBatch>[
        CallBatch(
          recordId: 'b2',
          name: '远端批次',
          createdAt: DateTime.utc(2026, 10, 1),
          updatedAt: DateTime.utc(2026, 10, 3),
          version: 2,
        ),
      ],
    );
    final List<DialBatch> saved = <DialBatch>[];
    final PcHubSyncService service = PcHubSyncService(
      gateway: gateway,
      loadAll: () async => <Customer>[],
      saveAll: (List<Customer> _) async {},
      batchGateway: gateway,
      loadBatches: () async => <DialBatch>[_batch('b1')],
      mergeBatches: (List<DialBatch> incoming) async => saved.addAll(incoming),
    );

    final PcHubSyncOutcome outcome = await service.sync();

    expect(gateway.pushedBatches.single.single.recordId, 'b1');
    expect(outcome.batchesPushed, 1);
    expect(outcome.batchesPulled, 1);
    expect(saved.single.id, 'b2');
  });

  test('since 早于本地 updatedAt 的批次才推送', () async {
    final _FakeBatchGateway gateway = _FakeBatchGateway();
    final PcHubSyncService service = PcHubSyncService(
      gateway: gateway,
      loadAll: () async => <Customer>[],
      saveAll: (List<Customer> _) async {},
      batchGateway: gateway,
      loadBatches: () async => <DialBatch>[
        _batch('old', updatedAt: DateTime.utc(2026, 10, 1)),
        _batch('new', updatedAt: DateTime.utc(2026, 10, 9)),
      ],
      mergeBatches: (List<DialBatch> _) async {},
    );

    final PcHubSyncOutcome outcome = await service.sync(
      since: DateTime.utc(2026, 10, 5),
    );

    expect(gateway.pushedBatches.single.single.recordId, 'new');
    expect(outcome.batchesPushed, 1);
  });

  test('未配置批次通道时不影响客户同步统计', () async {
    final _FakeBatchGateway gateway = _FakeBatchGateway();
    final PcHubSyncService service = PcHubSyncService(
      gateway: gateway,
      loadAll: () async => <Customer>[],
      saveAll: (List<Customer> _) async {},
    );

    final PcHubSyncOutcome outcome = await service.sync();
    expect(outcome.batchesPushed, 0);
    expect(outcome.batchesPulled, 0);
    expect(gateway.pushedBatches, isEmpty);
  });
}
