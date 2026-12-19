import 'package:auto_call/services/CustomerSyncService.dart';
import 'package:auto_call/services/PcHubClient.dart';
import 'package:auto_call/services/PcHubSyncService.dart';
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
  test('sync 走独立通话通道：推送本地增量并合并远端完整视图', () async {
    final _FakeCallGateway gateway = _FakeCallGateway(
      remoteCalls: <CallLog>[_call('c2', at: DateTime.utc(2026, 10, 3))],
    );
    final List<CallLog> saved = <CallLog>[];
    final PcHubSyncService service = PcHubSyncService(
      gateway: gateway,
      loadAll: () async => <Customer>[],
      saveAll: (List<Customer> _) async {},
      callLogGateway: gateway,
      loadCallLogs: () async => <CallLog>[_call('c1')],
      mergeCallLogs: (List<CallLog> merged) async => saved.addAll(merged),
    );

    final PcHubSyncOutcome outcome = await service.sync();

    expect(gateway.pushedCalls.single.single.recordId, 'c1');
    expect(outcome.callsPushed, 1);
    expect(outcome.callsPulled, 1);
    expect(saved.map((CallLog c) => c.recordId),
        containsAll(<String>['c1', 'c2']));
  });

  test('since 早于拨号时间的通话才推送', () async {
    final _FakeCallGateway gateway = _FakeCallGateway();
    final PcHubSyncService service = PcHubSyncService(
      gateway: gateway,
      loadAll: () async => <Customer>[],
      saveAll: (List<Customer> _) async {},
      callLogGateway: gateway,
      loadCallLogs: () async => <CallLog>[
        _call('old', at: DateTime.utc(2026, 10, 1)),
        _call('new', at: DateTime.utc(2026, 10, 9)),
      ],
      mergeCallLogs: (List<CallLog> _) async {},
    );

    final PcHubSyncOutcome outcome = await service.sync(
      since: DateTime.utc(2026, 10, 5),
    );

    expect(gateway.pushedCalls.single.single.recordId, 'new');
    expect(outcome.callsPushed, 1);
  });

  test('未配置通话通道时不影响客户同步统计', () async {
    final _FakeCallGateway gateway = _FakeCallGateway();
    final PcHubSyncService service = PcHubSyncService(
      gateway: gateway,
      loadAll: () async => <Customer>[],
      saveAll: (List<Customer> _) async {},
    );

    final PcHubSyncOutcome outcome = await service.sync();
    expect(outcome.callsPushed, 0);
    expect(outcome.callsPulled, 0);
    expect(gateway.pushedCalls, isEmpty);
  });
}
