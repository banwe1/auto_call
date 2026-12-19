import 'package:auto_call/services/CallLogCacheStore.dart';
import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

CallLog _log(String recordId, {int durationSec = 30}) => CallLog(
      recordId: recordId,
      number: '13800000000',
      dialedAt: DateTime.utc(2026, 10, 1, 9, 30),
      durationSec: durationSec,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('缓存覆盖式保存并读回', () async {
    final CallLogCacheStore store = CallLogCacheStore();
    expect(await store.loadAll(), isEmpty);

    await store.saveAll(<CallLog>[_log('c1'), _log('c2', durationSec: 50)]);
    final Map<String, CallLog> byId = <String, CallLog>{
      for (final CallLog c in await store.loadAll()) c.recordId: c,
    };
    expect(byId.length, 2);
    expect(byId['c2']!.durationSec, 50);
  });

  test('merge 把远端新增并入缓存且事实不覆盖', () async {
    final CallLogCacheStore store = CallLogCacheStore();
    await store.saveAll(<CallLog>[_log('c1', durationSec: 30)]);

    final List<CallLog> merged = await store.merge(<CallLog>[
      _log('c1', durationSec: 999),
      _log('c2', durationSec: 12),
    ]);
    final Map<String, CallLog> byId = <String, CallLog>{
      for (final CallLog c in merged) c.recordId: c,
    };
    expect(byId.length, 2);
    expect(byId['c1']!.durationSec, 30);
    expect(byId['c2']!.durationSec, 12);

    // 读回保持同样结果（已落盘）。
    expect((await store.loadAll()).length, 2);
  });

  test('空集合时清除缓存键', () async {
    final CallLogCacheStore store = CallLogCacheStore();
    await store.saveAll(<CallLog>[_log('c1')]);
    await store.saveAll(const <CallLog>[]);
    expect(await store.loadAll(), isEmpty);
  });
}
