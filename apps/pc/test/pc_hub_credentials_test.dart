import 'package:auto_call_pc/pc_hub/pc_hub_credentials.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryStore implements PcHubCredentialStore {
  _MemoryStore({this.value, this.failLoad = false, this.failSave = false});

  PcHubCredentials? value;
  bool failLoad;
  bool failSave;
  int saves = 0;

  @override
  Future<PcHubCredentials?> load() async {
    if (failLoad) throw StateError('load failed');
    return value;
  }

  @override
  Future<void> save(PcHubCredentials credentials) async {
    if (failSave) throw StateError('save failed');
    saves++;
    value = credentials;
  }
}

void main() {
  const PcHubCredentials fixed = PcHubCredentials(pairingCode: '123456');

  test('首次启动生成凭据并写入存储', () async {
    final _MemoryStore store = _MemoryStore();
    final PcHubCredentials result = await loadOrCreatePcHubCredentials(
      store,
      generator: () => fixed,
    );

    expect(result.pairingCode, '123456');
    expect(store.value?.pairingCode, '123456');
    expect(store.saves, 1);
  });

  test('已有凭据时直接复用，不再生成', () async {
    final _MemoryStore store = _MemoryStore(value: fixed);
    int generated = 0;
    final PcHubCredentials result = await loadOrCreatePcHubCredentials(
      store,
      generator: () {
        generated++;
        return PcHubCredentials.generate();
      },
    );

    expect(result.pairingCode, '123456');
    expect(generated, 0);
    expect(store.saves, 0);
  });

  test('读取失败时生成新凭据并保存', () async {
    final _MemoryStore store = _MemoryStore(failLoad: true);
    final PcHubCredentials result = await loadOrCreatePcHubCredentials(
      store,
      generator: () => fixed,
    );

    expect(result.pairingCode, '123456');
    expect(store.value?.pairingCode, '123456');
    expect(store.saves, 1);
  });

  test('保存失败仍返回本次可用的凭据', () async {
    final _MemoryStore store = _MemoryStore(failSave: true);
    final PcHubCredentials result = await loadOrCreatePcHubCredentials(
      store,
      generator: () => fixed,
    );

    expect(result.pairingCode, '123456');
    expect(store.value, isNull);
  });

  test('默认生成 6 位数字配对码且保留前导 0', () {
    for (int i = 0; i < 100; i++) {
      expect(
        PcHubCredentials.generate().pairingCode,
        matches(RegExp(r'^\d{6}$')),
      );
    }
  });

  test('服务端使用注入的配对码而不是随机值', () {
    final PcHubServer server = PcHubServer(port: 0, pairingCode: '654321');

    expect(server.pairingCode, '654321');
  });
}
