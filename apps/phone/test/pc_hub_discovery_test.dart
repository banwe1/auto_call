import 'package:auto_call/services/PcHubDiscovery.dart';
import 'package:bonsoir/bonsoir.dart';
import 'package:flutter_test/flutter_test.dart';

BonsoirService _service({
  String name = 'Auto Call PC Hub',
  List<String> hostAddresses = const <String>[],
  String? hostname,
  int port = 47832,
  Map<String, String> attributes = const <String, String>{'protocol': '1'},
}) {
  return BonsoirService.ignoreNorms(
    name: name,
    type: '_autocall._tcp',
    hostAddresses: hostAddresses,
    hostname: hostname,
    port: port,
    attributes: attributes,
  );
}

void main() {
  group('PcHubDiscoveredServer.fromService', () {
    test('优先使用 IPv4 地址', () {
      final PcHubDiscoveredServer? server = PcHubDiscoveredServer.fromService(
        _service(hostAddresses: <String>['fe80::1', '192.168.1.5']),
      );
      expect(server, isNotNull);
      expect(server!.host, '192.168.1.5');
      expect(server.port, 47832);
      expect(server.protocolVersion, '1');
    });

    test('没有 IPv4 时回退 mDNS 主机名', () {
      final PcHubDiscoveredServer? server = PcHubDiscoveredServer.fromService(
        _service(hostAddresses: <String>['fe80::1'], hostname: 'pchub.local'),
      );
      expect(server!.host, 'pchub.local');
    });

    test('主机名与 IPv4 都缺时使用全局 IPv6', () {
      final PcHubDiscoveredServer? server = PcHubDiscoveredServer.fromService(
        _service(hostAddresses: <String>['2001:db8::1']),
      );
      expect(server!.host, '2001:db8::1');
    });

    test('带 scope 的链路本地 IPv6 不能作为地址', () {
      final PcHubDiscoveredServer? server = PcHubDiscoveredServer.fromService(
        _service(hostAddresses: <String>['fe80::1%wlan0']),
      );
      expect(server, isNull);
    });

    test('端口非法时不可用', () {
      expect(
        PcHubDiscoveredServer.fromService(
          _service(hostAddresses: <String>['192.168.1.5'], port: 0),
        ),
        isNull,
      );
    });

    test('服务名为空时用主机名兜底', () {
      final PcHubDiscoveredServer? server = PcHubDiscoveredServer.fromService(
        _service(name: '  ', hostAddresses: <String>['192.168.1.5']),
      );
      expect(server!.name, '192.168.1.5');
      expect(server.label, '192.168.1.5（192.168.1.5:47832）');
    });

    test('局域网地址拼成 http URI', () {
      final PcHubDiscoveredServer server = PcHubDiscoveredServer.fromService(
        _service(hostAddresses: <String>['10.0.0.9'], port: 47832),
      )!;
      expect(server.uri.toString(), 'http://10.0.0.9:47832');
    });
  });

  group('PcHubDiscovery.merge', () {
    test('新增后按名称排序', () {
      List<PcHubDiscoveredServer> list = const <PcHubDiscoveredServer>[];
      list = PcHubDiscovery.merge(
        list,
        const PcHubDiscoveredServer(name: 'B', host: '10.0.0.2', port: 1),
      );
      list = PcHubDiscovery.merge(
        list,
        const PcHubDiscoveredServer(name: 'A', host: '10.0.0.1', port: 1),
      );
      expect(list.map((PcHubDiscoveredServer s) => s.name), <String>['A', 'B']);
    });

    test('同一 host:port 不重复添加', () {
      final List<PcHubDiscoveredServer> first = PcHubDiscovery.merge(
        const <PcHubDiscoveredServer>[],
        const PcHubDiscoveredServer(name: 'PC', host: '10.0.0.1', port: 1),
      );
      final List<PcHubDiscoveredServer> second = PcHubDiscovery.merge(
        first,
        const PcHubDiscoveredServer(name: 'PC', host: '10.0.0.1', port: 1),
      );
      expect(second.length, 1);
      expect(identical(first, second), isTrue);
    });

    test('名称变化时原地更新', () {
      final List<PcHubDiscoveredServer> first = PcHubDiscovery.merge(
        const <PcHubDiscoveredServer>[],
        const PcHubDiscoveredServer(
          name: 'PC',
          host: '10.0.0.1',
          port: 1,
          protocolVersion: '1',
        ),
      );
      final List<PcHubDiscoveredServer> second = PcHubDiscovery.merge(
        first,
        const PcHubDiscoveredServer(
          name: 'PC (2)',
          host: '10.0.0.1',
          port: 1,
          protocolVersion: '2',
        ),
      );
      expect(second.length, 1);
      expect(second.single.name, 'PC (2)');
      expect(second.single.protocolVersion, '2');
    });

    test('同一 serverId 的 mDNS/UDP 结果合并为一条', () {
      final List<PcHubDiscoveredServer> first = PcHubDiscovery.merge(
        const <PcHubDiscoveredServer>[],
        const PcHubDiscoveredServer(
          name: '办公室电脑',
          host: 'pchub.local',
          port: 47832,
          protocolVersion: '2',
          serverId: 'pc-1',
        ),
      );
      final List<PcHubDiscoveredServer> second = PcHubDiscovery.merge(
        first,
        const PcHubDiscoveredServer(
          name: '办公室电脑',
          host: '192.168.2.54',
          port: 47832,
          protocolVersion: '2',
          serverId: 'pc-1',
          pairHint: 'hint',
        ),
      );
      expect(second.length, 1);
      expect(second.single.host, '192.168.2.54');
      expect(second.single.pairHint, 'hint');
    });
  });

  group('PcHubDiscovery.remove', () {
    test('移除匹配项，未命中时原样返回', () {
      const PcHubDiscoveredServer a =
          PcHubDiscoveredServer(name: 'A', host: '10.0.0.1', port: 1);
      const PcHubDiscoveredServer b =
          PcHubDiscoveredServer(name: 'B', host: '10.0.0.2', port: 1);
      const List<PcHubDiscoveredServer> list = <PcHubDiscoveredServer>[a, b];

      expect(PcHubDiscovery.remove(list, a), <PcHubDiscoveredServer>[b]);
      expect(identical(PcHubDiscovery.remove(list, a), list), isFalse);
      expect(identical(PcHubDiscovery.remove(list, b), list), isFalse);
    });

    test('集合里没有目标时返回同一对象', () {
      const PcHubDiscoveredServer a =
          PcHubDiscoveredServer(name: 'A', host: '10.0.0.1', port: 1);
      const PcHubDiscoveredServer other =
          PcHubDiscoveredServer(name: 'X', host: '10.0.0.9', port: 9);
      const List<PcHubDiscoveredServer> list = <PcHubDiscoveredServer>[a];
      expect(identical(PcHubDiscovery.remove(list, other), list), isTrue);
    });

    test('同一 serverId 换地址后按 id 移除', () {
      const PcHubDiscoveredServer a = PcHubDiscoveredServer(
        name: 'A',
        host: 'pchub.local',
        port: 47832,
        serverId: 'pc-1',
      );
      const PcHubDiscoveredServer sameIdOtherHost = PcHubDiscoveredServer(
        name: 'A',
        host: '10.0.0.9',
        port: 47832,
        serverId: 'pc-1',
      );
      const List<PcHubDiscoveredServer> list = <PcHubDiscoveredServer>[a];
      expect(PcHubDiscovery.remove(list, sameIdOtherHost), isEmpty);
    });
  });

  group('PcHubDiscoveredServer.isIpv4', () {
    test('常见边界', () {
      expect(PcHubDiscoveredServer.isIpv4('192.168.1.5'), isTrue);
      expect(PcHubDiscoveredServer.isIpv4('255.255.255.255'), isTrue);
      expect(PcHubDiscoveredServer.isIpv4('256.1.1.1'), isFalse);
      expect(PcHubDiscoveredServer.isIpv4('1.2.3'), isFalse);
      expect(PcHubDiscoveredServer.isIpv4('1.2.3.4.5'), isFalse);
      expect(PcHubDiscoveredServer.isIpv4('a.b.c.d'), isFalse);
      expect(PcHubDiscoveredServer.isIpv4('fe80::1'), isFalse);
    });
  });
}
