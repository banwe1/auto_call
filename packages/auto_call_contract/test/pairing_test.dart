import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:test/test.dart';

void main() {
  group('PairingPayload', () {
    final String serverId = generateDeviceUuidV4();

    test('encode / tryParse 往返一致', () {
      final PairingPayload payload = PairingPayload(
        serverId: serverId,
        name: '我的电脑',
        host: '192.168.2.54',
        port: 47832,
        code: '012345',
      );

      final PairingPayload? parsed = PairingPayload.tryParse(payload.encode());
      expect(parsed, isNotNull);
      expect(parsed!.serverId, serverId);
      expect(parsed.name, '我的电脑');
      expect(parsed.host, '192.168.2.54');
      expect(parsed.port, 47832);
      expect(parsed.code, '012345');
    });

    test('名称中的空格与特殊字符会被正确编码/解码', () {
      final PairingPayload payload = PairingPayload(
        serverId: serverId,
        name: '办公室 PC & 备用',
        host: 'pc.local',
        port: 47832,
        code: '999999',
      );

      final String encoded = payload.encode();
      expect(encoded, contains('name='));
      expect(encoded, isNot(contains(' ')));

      final PairingPayload? parsed = PairingPayload.tryParse(encoded);
      expect(parsed?.name, '办公室 PC & 备用');
      expect(parsed?.host, 'pc.local');
    });

    test('允许首尾空白', () {
      final PairingPayload payload = PairingPayload(
        serverId: serverId,
        name: 'PC',
        host: '10.0.0.8',
        port: 50000,
        code: '123456',
      );
      expect(PairingPayload.tryParse('  ${payload.encode()}  '), isNotNull);
    });

    test('非法 scheme / action 返回 null', () {
      expect(
        PairingPayload.tryParse('https://pair?code=123456'),
        isNull,
      );
      expect(
        PairingPayload.tryParse('autocall://other?code=123456'),
        isNull,
      );
    });

    test('非法 serverId / host / port / code 返回 null', () {
      final String base = Uri(
        scheme: 'autocall',
        host: 'pair',
        queryParameters: <String, String>{
          'serverId': serverId,
          'name': 'PC',
          'host': '192.168.2.54',
          'port': '47832',
          'code': '123456',
          'v': '1',
        },
      ).toString();

      expect(
          PairingPayload.tryParse(base.replaceFirst(serverId, 'bad')), isNull);
      expect(
        PairingPayload.tryParse(
          base.replaceFirst('host=192.168.2.54', 'host='),
        ),
        isNull,
      );
      expect(
        PairingPayload.tryParse(base.replaceFirst('port=47832', 'port=70000')),
        isNull,
      );
      expect(
        PairingPayload.tryParse(base.replaceFirst('code=123456', 'code=12345')),
        isNull,
      );
      expect(
        PairingPayload.tryParse(
            base.replaceFirst('code=123456', 'code=12345a')),
        isNull,
      );
    });

    test('空串与非 URI 返回 null', () {
      expect(PairingPayload.tryParse(''), isNull);
      expect(PairingPayload.tryParse('   '), isNull);
      expect(PairingPayload.tryParse('not a uri'), isNull);
    });
  });
}
