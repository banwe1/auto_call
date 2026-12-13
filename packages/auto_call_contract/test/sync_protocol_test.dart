import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:test/test.dart';

void main() {
  group('SyncProtocol 常量', () {
    test('协议版本有值且为正数', () {
      expect(SyncProtocol.version, greaterThan(0));
    });

    test('默认端口落在合法非特权端口区间', () {
      expect(SyncProtocol.defaultPort, inInclusiveRange(1024, 65535));
      expect(SyncProtocol.discoveryPort, inInclusiveRange(1024, 65535));
    });

    test('UDP 发现探针与设备头常量有值', () {
      expect(SyncProtocol.discoveryProbe, isNotEmpty);
      expect(SyncProtocol.deviceIdHeader, 'X-Device-Id');
    });

    test('延迟/遥测/同步消息类型有值且互不重复', () {
      final List<String> messages = <String>[
        SyncProtocol.msgLatencyPing,
        SyncProtocol.msgLatencyPong,
        SyncProtocol.msgDeviceTelemetry,
        SyncProtocol.msgPush,
        SyncProtocol.msgPushAck,
        SyncProtocol.msgChanges,
        SyncProtocol.msgSyncRequest,
        SyncProtocol.msgSyncRequestAck,
      ];
      for (final String message in messages) {
        expect(message, isNotEmpty);
      }
      expect(messages.toSet().length, messages.length);
    });

    test('同步实体类型稳定且唯一', () {
      expect(SyncProtocol.entityTypes, hasLength(4));
      expect(SyncProtocol.entityTypes.toSet(), hasLength(4));
      expect(SyncProtocol.entityTypes, contains(SyncProtocol.entityContact));
      expect(SyncProtocol.entityTypes, contains(SyncProtocol.entityCallBatch));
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
