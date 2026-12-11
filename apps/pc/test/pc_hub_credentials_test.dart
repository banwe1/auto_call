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
  const PcHubCredentials fixed = PcHubCredentials(
    token: 'token-fixed', // security-ignore 单元测试占位凭据，非真实通行证
    pairingCode: 'code-fixed',
  );

  test('首次启动生成凭据并写入存储', () async {
    final _MemoryStore store = _MemoryStore();
    final PcHubCredentials result = await loadOrCreatePcHubCredentials(
      store,
      generator: () => fixed,
    );

    expect(result.token, 'token-fixed');
    expect(result.pairingCode, 'code-fixed');
    expect(store.value?.token, 'token-fixed');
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

    expect(result.token, 'token-fixed');
    expect(generated, 0);
    expect(store.saves, 0);
  });

  test('读取失败时生成新凭据并保存', () async {
    final _MemoryStore store = _MemoryStore(failLoad: true);
    final PcHubCredentials result = await loadOrCreatePcHubCredentials(
      store,
      generator: () => fixed,
    );

    expect(result.token, 'token-fixed');
    expect(store.value?.token, 'token-fixed');
    expect(store.saves, 1);
  });

  test('保存失败仍返回本次可用的凭据', () async {
    final _MemoryStore store = _MemoryStore(failSave: true);
    final PcHubCredentials result = await loadOrCreatePcHubCredentials(
      store,
      generator: () => fixed,
    );

    expect(result.token, 'token-fixed');
    expect(store.value, isNull);
  });

  test('默认生成：token 32 位 hex、配对码 8 位 hex 且互不相同', () {
    final PcHubCredentials first = PcHubCredentials.generate();
    final PcHubCredentials second = PcHubCredentials.generate();

    expect(first.token, matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(first.pairingCode, matches(RegExp(r'^[0-9a-f]{8}$')));
    expect(
      first.token == second.token && first.pairingCode == second.pairingCode,
      isFalse,
    );
  });

  test('服务端使用注入的凭据而不是随机值', () {
    final PcHubServer server = PcHubServer(
      port: 0,
      token: 'token-fixed', // security-ignore 单元测试占位凭据，非真实通行证
      pairingCode: 'code-fixed',
    );

    expect(server.token, 'token-fixed');
    expect(server.pairingCode, 'code-fixed');
  });
}
