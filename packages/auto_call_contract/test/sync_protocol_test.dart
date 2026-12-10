import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:test/test.dart';

void main() {
  group('SyncProtocol 常量', () {
    test('协议版本有值且为正数', () {
      expect(SyncProtocol.version, greaterThan(0));
    });

    test('默认端口落在合法非特权端口区间', () {
      expect(SyncProtocol.defaultPort, inInclusiveRange(1024, 65535));
    });

    test('mDNS 服务类型格式正确', () {
      expect(SyncProtocol.serviceType.startsWith('_'), isTrue);
      expect(SyncProtocol.serviceType.endsWith('._tcp'), isTrue);
    });

    test('所有 HTTP/WS 路径均以 /api/ 开头且互不重复', () {
      final List<String> paths = <String>[
        SyncProtocol.healthPath,
        SyncProtocol.pairPath,
        SyncProtocol.changesPath,
        SyncProtocol.pushPath,
        SyncProtocol.websocketPath,
      ];

      for (final String path in paths) {
        expect(path.startsWith('/api/'), isTrue, reason: path);
      }
      expect(paths.toSet().length, paths.length);
    });
  });
}