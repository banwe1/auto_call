import 'package:auto_call/services/PcHubSettingsStore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('PcHubSettingsStore 最近使用', () {
    test('按 serverId 去重并保留最新使用', () async {
      final PcHubSettingsStore store = PcHubSettingsStore();
      await store.rememberServer(
        Uri.parse('http://192.168.2.54:47832'),
        serverDeviceId: 'pc-1',
        serverName: '办公室电脑',
      );
      await store.rememberServer(
        Uri.parse('http://192.168.2.55:47832'),
        serverDeviceId: 'pc-2',
        serverName: '家里电脑',
      );
      await store.rememberServer(
        Uri.parse('http://192.168.2.99:47832'),
        serverDeviceId: 'pc-1',
        serverName: '办公室电脑（新 IP）',
      );

      final List<PcHubRecentServer> list = await store.loadRecentServers();
      expect(list, hasLength(2));
      expect(list.first.serverId, 'pc-1');
      expect(list.first.baseUrl, 'http://192.168.2.99:47832');
      expect(list.last.serverId, 'pc-2');
    });

    test('删除最近使用不影响其它记录', () async {
      final PcHubSettingsStore store = PcHubSettingsStore();
      await store.rememberServer(
        Uri.parse('http://192.168.2.54:47832'),
        serverDeviceId: 'pc-1',
      );
      await store.rememberServer(
        Uri.parse('http://192.168.2.55:47832'),
        serverDeviceId: 'pc-2',
      );
      await store.removeRecentServer(serverDeviceId: 'pc-1');
      final List<PcHubRecentServer> list = await store.loadRecentServers();
      expect(list, hasLength(1));
      expect(list.single.serverId, 'pc-2');
    });
  });

  group('PcHubSettingsStore 黑名单', () {
    test('拉黑移除最近记录并按 id / host 命中', () async {
      final PcHubSettingsStore store = PcHubSettingsStore();
      final Uri uri = Uri.parse('http://192.168.2.54:47832');
      await store.rememberServer(
        uri,
        serverDeviceId: 'pc-1',
        serverName: '办公室电脑',
      );

      await store.blockServer(
        uri,
        serverDeviceId: 'pc-1',
        serverName: '办公室电脑',
      );

      expect(await store.loadRecentServers(), isEmpty);
      expect(
        await store.isServerBlacklisted(serverDeviceId: 'pc-1'),
        isTrue,
      );
      expect(await store.isServerBlacklisted(host: '192.168.2.54'), isTrue);
      expect(
        await store.isServerBlacklisted(host: '192.168.2.55'),
        isFalse,
      );
    });

    test('解除拉黑后可再次连接', () async {
      final PcHubSettingsStore store = PcHubSettingsStore();
      final Uri uri = Uri.parse('http://192.168.2.54:47832');
      await store.blockServer(uri, serverDeviceId: 'pc-1');
      await store.unblockServer(serverDeviceId: 'pc-1');
      expect(
        await store.isServerBlacklisted(serverDeviceId: 'pc-1'),
        isFalse,
      );
      expect(await store.loadBlacklistedServers(), isEmpty);
    });
  });
}
