import 'package:auto_call_pc/pc_hub/pc_hub_credentials.dart';
import 'package:auto_call_pc/pc_hub/pc_hub_server.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeStore implements PcHubCredentialStore {
  PcHubCredentials? saved;

  @override
  Future<PcHubCredentials?> load() async => saved;

  @override
  Future<void> save(PcHubCredentials credentials) async {
    saved = credentials;
  }
}

void main() {
  group('rotatePairingCode', () {
    test('生成新 6 位码，持久化并回调', () async {
      final _FakeStore store = _FakeStore();
      final PcHubServer server = PcHubServer(
        pairingCode: '123456',
        credentialStore: store,
        latencyInterval: Duration.zero,
      );
      String? notified;
      server.onPairingCodeChanged = (String code) => notified = code;

      final String next = await server.rotatePairingCode();

      expect(RegExp(r'^\d{6}$').hasMatch(next), isTrue);
      expect(server.pairingCode, next);
      expect(notified, next);
      expect(store.saved?.pairingCode, next);
    });

    test('无 credentialStore 时仍可刷新（内存生效）', () async {
      final PcHubServer server = PcHubServer(
        pairingCode: '000001',
        latencyInterval: Duration.zero,
      );
      final String next = await server.rotatePairingCode();
      expect(server.pairingCode, next);
      expect(RegExp(r'^\d{6}$').hasMatch(next), isTrue);
    });
  });
}
