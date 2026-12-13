import 'dart:convert';
import 'dart:typed_data';

import 'package:auto_call/services/PcHubClient.dart';
import 'package:auto_call/services/CustomerSyncService.dart';
import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// 用内存适配器替换真实网络，断言请求路径/方法/请求头/请求体。
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(Map<String, dynamic> body, [int status = 200]) =>
    ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );

Map<String, dynamic> _recordJson({
  String uid = 'u1',
  String name = '张三',
  int version = 1,
}) =>
    <String, dynamic>{
      'uid': uid,
      'name': name,
      'phone': '13800000000',
      'tag': '客户',
      'rating': 1,
      'createdAt': '2026-12-01T00:00:00.000Z',
      'note': <String, dynamic>{},
      'version': version,
      'updatedAt': '2026-12-09T00:00:00.000Z',
    };

PcHubClient _client(_FakeAdapter adapter, {String? token}) {
  final Dio dio = Dio();
  dio.httpClientAdapter = adapter;
  return PcHubClient(
    baseUri: Uri.parse('https://pchub.example.com'),
    token: token,
    dio: dio,
  );
}

void main() {
  group('PcHubEndpoint', () {
    test('省略协议时默认 https', () {
      final Uri uri = PcHubEndpoint.parse('pchub.example.com');
      expect(uri.scheme, 'https');
      expect(uri.host, 'pchub.example.com');
      expect(uri.path, '');
      expect(uri.port, 443);
    });

    test('保留端口与路径前缀并去掉结尾斜杠', () {
      final Uri uri = PcHubEndpoint.parse('https://pchub.example.com:8443/pc/');
      expect(uri.port, 8443);
      expect(uri.path, '/pc');
    });

    test('私有地址允许 http（本地调试）', () {
      final Uri uri = PcHubEndpoint.parse('http://192.168.1.5:47832');
      expect(uri.scheme, 'http');
      expect(uri.port, 47832);
    });

    test('局域网裸地址自动补 http 与 47832', () {
      final Uri uri = PcHubEndpoint.parse('192.168.2.54');
      expect(uri.scheme, 'http');
      expect(uri.host, '192.168.2.54');
      expect(uri.port, 47832);
      expect(
        PcHubEndpoint.formatServerUrl('192.168.2.54'),
        'http://192.168.2.54:47832',
      );
      expect(
        PcHubEndpoint.formatServerUrl('192.168.2.54:50000'),
        'http://192.168.2.54:50000',
      );
      expect(
        PcHubEndpoint.formatServerUrl('http://192.168.2.54'),
        'http://192.168.2.54:47832',
      );
    });

    test('二维码配对串解析为可连接地址', () {
      final String raw = const PairingPayload(
        serverId: '4a3f0c3e-7f11-4a45-9f6c-1c3c7f7b1a11',
        name: '办公室电脑',
        host: '192.168.2.54',
        port: 47832,
        code: '012345',
      ).encode();
      final Uri uri = PcHubEndpoint.parse(raw);
      expect(uri.scheme, 'http');
      expect(uri.host, '192.168.2.54');
      expect(uri.port, 47832);
    });

    test('公网地址使用 http 会被拒绝', () {
      expect(
        () => PcHubEndpoint.parse('http://example.com'),
        throwsA(isA<PcHubEndpointException>()),
      );
    });

    test('空地址与非 http(s) 协议会被拒绝', () {
      expect(
        () => PcHubEndpoint.parse('  '),
        throwsA(isA<PcHubEndpointException>()),
      );
      expect(
        () => PcHubEndpoint.parse('ftp://pchub.example.com'),
        throwsA(isA<PcHubEndpointException>()),
      );
    });

    test('私有地址识别', () {
      for (final String host in <String>[
        '10.1.2.3',
        '172.16.0.1',
        '172.31.255.255',
        '192.168.0.10',
        '127.0.0.1',
        '169.254.1.1',
        'pc-hub.local',
        'localhost',
        '::1',
        'fd00::1',
      ]) {
        expect(PcHubEndpoint.isPrivateHost(host), isTrue, reason: host);
      }
      for (final String host in <String>[
        '172.32.0.1',
        '8.8.8.8',
        'example.com',
        '1.1.1.1',
      ]) {
        expect(PcHubEndpoint.isPrivateHost(host), isFalse, reason: host);
      }
    });
  });

  group('PcHubClient', () {
    test('配对：POST /api/pair 并带上配对码，返回 token', () async {
      final _FakeAdapter adapter = _FakeAdapter(
        (RequestOptions options) async =>
            _jsonBody(<String, dynamic>{'token': 't1'}),
      );
      final PcHubClient client = _client(adapter);

      final String token = await client.pair('12345678');

      final RequestOptions request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.uri.path, '/api/pair');
      expect((request.data as Map<String, dynamic>)['pairingCode'], '12345678');
      expect(token, 't1');
      expect(client.token, 't1');
    });

    test('发现结果带 discoveryToken 时不发送配对码', () async {
      final _FakeAdapter adapter = _FakeAdapter(
        (RequestOptions options) async =>
            _jsonBody(<String, dynamic>{'token': 't2'}),
      );
      final PcHubClient client = _client(adapter);

      await client.pair('',
          discoveryToken: 'hint-1'); // security-ignore 单元测试占位发现令牌，非真实凭据

      final Map<String, dynamic> data =
          adapter.requests.single.data as Map<String, dynamic>;
      expect(data.containsKey('pairingCode'), isFalse);
      expect(data['discoveryToken'], 'hint-1');
    });

    test('拉取增量：带上 since 与 Bearer 头，并解析记录', () async {
      final _FakeAdapter adapter = _FakeAdapter(
        (RequestOptions options) async => _jsonBody(<String, dynamic>{
          'records': <Map<String, dynamic>>[_recordJson()],
          'serverTime': '2026-12-09T01:00:00.000Z',
        }),
      );
      final PcHubClient client = _client(adapter, token: 't1');
      final DateTime since = DateTime.utc(2026, 12, 8, 12);

      final PcHubChanges changes = await client.fetchChanges(since: since);

      final RequestOptions request = adapter.requests.single;
      expect(request.method, 'GET');
      expect(request.uri.path, '/api/sync/changes');
      expect(request.uri.queryParameters['since'], '2026-12-08T12:00:00.000Z');
      expect(request.headers['Authorization'], 'Bearer t1');
      expect(changes.records, hasLength(1));
      expect(changes.records.single.uid, 'u1');
      expect(changes.serverTime?.isUtc, isTrue);
    });

    test('推送：POST /api/sync/push，解析 toPush 与 saved', () async {
      final _FakeAdapter adapter = _FakeAdapter(
        (RequestOptions options) async => _jsonBody(<String, dynamic>{
          'saved': <Map<String, dynamic>>[_recordJson()],
          'toPush': <Map<String, dynamic>>[
            _recordJson(uid: 'u2', name: '李四', version: 3),
          ],
          'remoteNewer': 1,
          'localNewer': 0,
        }),
      );
      final PcHubClient client = _client(adapter, token: 't1');
      final CustomerSyncRecord record =
          CustomerSyncRecord.fromJson(_recordJson());

      final PcHubPushResult result =
          await client.push(<CustomerSyncRecord>[record]);

      final RequestOptions request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.uri.path, '/api/sync/push');
      final Map<String, dynamic> data = request.data as Map<String, dynamic>;
      expect(data['records'], hasLength(1));
      expect(result.savedCount, 1);
      expect(result.adopt.single.uid, 'u2');
    });

    test('推送：解析服务端 acked 列表，只有被确认的才出队', () async {
      final _FakeAdapter adapter = _FakeAdapter(
        (RequestOptions options) async => _jsonBody(<String, dynamic>{
          'saved': <Map<String, dynamic>>[_recordJson()],
          'acked': <String, dynamic>{
            'contact': <String>['u1'],
          },
          'stats': <String, dynamic>{
            'inserted': 1,
            'updated': 0,
            'unchanged': 0,
          },
        }),
      );
      final PcHubClient client = _client(adapter, token: 't1');
      final CustomerSyncRecord record =
          CustomerSyncRecord.fromJson(_recordJson());

      final PcHubPushResult result =
          await client.push(<CustomerSyncRecord>[record]);

      expect(result.ackedUids, <String>{'u1'});
      expect(result.savedCount, 1);
    });

    test('401 映射为配对码/通行证错误', () async {
      final _FakeAdapter adapter = _FakeAdapter(
        (RequestOptions options) async =>
            _jsonBody(<String, dynamic>{'error': 'unauthorized'}, 401),
      );
      final PcHubClient client = _client(adapter);

      expect(
        () => client.pair('bad'),
        throwsA(
          isA<PcHubException>().having(
            (PcHubException error) => error.message,
            'message',
            contains('配对码'),
          ),
        ),
      );
    });
  });
}
