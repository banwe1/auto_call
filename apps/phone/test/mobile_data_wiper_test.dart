import 'package:auto_call/services/MobileDataWiper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MobileDataWiper', () {
    late List<String> calls;

    MobileDataWiper buildWiper() {
      calls = <String>[];
      return MobileDataWiper(
        clearCustomers: () async => calls.add('customers'),
        clearBatches: () async => calls.add('batches'),
        clearCallLogs: () async => calls.add('callLogs'),
        clearOutbox: () async => calls.add('outbox'),
        resetSyncState: () async => calls.add('syncState'),
        clearPairing: () async => calls.add('pairing'),
        onChanged: () async => calls.add('changed'),
      );
    }

    test('业务数据清空保留配对信息', () async {
      final MobileDataWiper wiper = buildWiper();
      await wiper.wipe(MobileDataClearScope.businessData);
      expect(calls, <String>[
        'customers',
        'batches',
        'callLogs',
        'outbox',
        'syncState',
        'changed',
      ]);
    });

    test('同步缓存重置不动业务数据与配对', () async {
      final MobileDataWiper wiper = buildWiper();
      await wiper.wipe(MobileDataClearScope.syncCache);
      expect(calls, <String>['outbox', 'syncState', 'changed']);
    });

    test('解除配对与远程擦除清空配对信息', () async {
      for (final MobileDataClearScope scope in <MobileDataClearScope>[
        MobileDataClearScope.unpairAndClear,
        MobileDataClearScope.remoteWipe,
      ]) {
        final MobileDataWiper wiper = buildWiper();
        await wiper.wipe(scope);
        expect(calls, <String>[
          'customers',
          'batches',
          'callLogs',
          'outbox',
          'syncState',
          'pairing',
          'changed',
        ]);
      }
    });
  });
}
