import 'package:auto_call/services/CustomerSyncService.dart';
import 'package:auto_call/services/PcHubClient.dart';
import 'package:auto_call/services/PcHubManualSync.dart';
import 'package:auto_call/viewmodels/Customer.dart';
import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeCallGateway implements PcHubGateway, PcHubCallLogGateway {
  _FakeCallGateway({this.remoteCalls = const <CallLog>[]});

  final List<CallLog> remoteCalls;
  final List<List<CallLog>> pushedCalls = <List<CallLog>>[];
  DateTime? lastSince;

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
  Future<PcHubCallLogPushResult> pushCallLogs(List<CallLog> calls) async {
    pushedCalls.add(calls);
    return PcHubCallLogPushResult(
      savedCount: calls.length,
      ackedIds: calls.map((CallLog c) => c.recordId).toSet(),
    );
  }

  @override
  Future<PcHubCallLogChanges> fetchCallLogChanges({DateTime? since}) async {
    lastSince = since;
    return PcHubCallLogChanges(calls: remoteCalls);
  }
}

CallLog _call(String recordId, {DateTime? at}) => CallLog(
      recordId: recordId,
      number: '13800000000',
      dialedAt: at ?? DateTime.utc(2026, 10, 2),
      durationSec: 30,
    );

void main() {
  test('待上传计数包含通话增量', () async {
    final PcHubManualSync manual = PcHubManualSync(
      clientBuilder: () async => null,
      loadAll: () async => <Customer>[],
      saveAll: (List<Customer> _) async {},
      lastSyncedAt: () async => DateTime.utc(2026, 10, 5),
      loadCallLogs: () async => <CallLog>[
        _call('old', at: DateTime.utc(2026, 10, 1)),
        _call('new', at: DateTime.utc(2026, 10, 9)),
      ],
    );

    expect(await manual.pendingUploadCount(), 1);
  });

  test('上传把较新通话推给 PC', () async {
    final _FakeCallGateway gateway = _FakeCallGateway();
    final PcHubManualSync manual = PcHubManualSync(
      clientBuilder: () async => gateway,
      loadAll: () async => <Customer>[],
      saveAll: (List<Customer> _) async {},
      lastSyncedAt: () async => DateTime.utc(2026, 10, 5),
      loadCallLogs: () async => <CallLog>[
        _call('new', at: DateTime.utc(2026, 10, 9)),
      ],
    );

    final PcHubManualSyncResult result = await manual.upload();

    expect(result.callsPushed, 1);
    expect(gateway.pushedCalls.single.single.recordId, 'new');
  });

  test('拉取合并远端通话并写回完整视图', () async {
    final _FakeCallGateway gateway = _FakeCallGateway(
      remoteCalls: <CallLog>[_call('c2', at: DateTime.utc(2026, 10, 3))],
    );
    final List<CallLog> merged = <CallLog>[];
    final PcHubManualSync manual = PcHubManualSync(
      clientBuilder: () async => gateway,
      loadAll: () async => <Customer>[],
      saveAll: (List<Customer> _) async {},
      lastSyncedAt: () async => DateTime.utc(2026, 10, 5),
      loadCallLogs: () async => <CallLog>[_call('c1')],
      mergeCallLogs: (List<CallLog> calls) async => merged.addAll(calls),
    );

    final PcHubManualSyncResult result = await manual.pull();

    expect(result.callsPulled, 1);
    expect(merged.map((CallLog c) => c.recordId),
        containsAll(<String>['c1', 'c2']));
  });

  test('远端无通话变更时拉取返回 0', () async {
    final _FakeCallGateway gateway = _FakeCallGateway();
    final PcHubManualSync manual = PcHubManualSync(
      clientBuilder: () async => gateway,
      loadAll: () async => <Customer>[],
      saveAll: (List<Customer> _) async {},
      lastSyncedAt: () async => DateTime.utc(2026, 10, 5),
      loadCallLogs: () async => <CallLog>[],
      mergeCallLogs: (List<CallLog> _) async {},
    );

    final PcHubManualSyncResult result = await manual.pull();
    expect(result.callsPulled, 0);
  });
}
