import 'dart:convert';
import 'dart:io';

import 'package:auto_call_contract/auto_call_contract.dart';

/// 手机端最简同步客户端，只打 [SyncProtocol] 里定义的真实路由。
///
/// 供端到端测试与联调脚本复用；不依赖手机端业务代码，只依赖共享契约。
class PhoneClient {
  /// [baseUrl] 形如 `http://127.0.0.1:<port>`（PC Hub 本机回环例外，允许明文）。
  PhoneClient({required this.baseUrl, String? deviceId})
    : deviceId = deviceId ?? generateDeviceUuidV4();

  /// PC Hub 的根地址，末尾不带斜杠。
  final String baseUrl;

  /// 持久化设备 UUID 的测试替身；同一 deviceId 重新配对仍识别为同一设备。
  final String deviceId;

  final HttpClient _client = HttpClient();

  /// 配对成功后由 [pair] 写入；之后所有请求自动带 `Authorization`。
  String? token;

  Future<(int, Map<String, dynamic>)> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool authorized = true,
  }) async {
    final Uri uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
    final HttpClientRequest request = await _client.openUrl(method, uri);
    if (authorized && token != null) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      request.headers.set(SyncProtocol.deviceIdHeader, deviceId);
    }
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
    }
    final HttpClientResponse response = await request.close();
    final String text = await utf8.decoder.bind(response).join();
    final Map<String, dynamic> decoded = text.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(text) as Map<String, dynamic>;
    return (response.statusCode, decoded);
  }

  /// `GET /api/health`，免鉴权。
  Future<(int, Map<String, dynamic>)> health() =>
      _send('GET', SyncProtocol.healthPath, authorized: false);

  /// `POST /api/pair`；成功时把返回的 token 记到 [token]。
  Future<(int, Map<String, dynamic>)> pair(String code) async {
    final (int status, Map<String, dynamic> body) = await _send(
      'POST',
      SyncProtocol.pairPath,
      body: <String, dynamic>{
        'pairingCode': code,
        'deviceId': deviceId,
        'deviceName': '测试手机',
        'platform': 'test',
        'appVersion': '0.2.0',
        'systemVersion': 'test',
        'batteryLevel': 80,
      },
      authorized: false,
    );
    if (status == HttpStatus.ok) {
      final Object? issued = body['token'];
      token = issued?.toString();
    }
    return (status, body);
  }

  /// `GET /api/sync/changes`；传入 [since] 时只取更新时间更晚的记录。
  Future<(int, Map<String, dynamic>)> pull({DateTime? since}) => _send(
    'GET',
    SyncProtocol.changesPath,
    query: since == null
        ? null
        : <String, String>{'since': since.toIso8601String()},
  );

  /// `POST /api/sync/push`，响应含 `saved` / `toPush` / `remoteNewer` / `localNewer`。
  Future<(int, Map<String, dynamic>)> push(List<CustomerContact> records) =>
      _send(
        'POST',
        SyncProtocol.pushPath,
        body: <String, dynamic>{
          'records': records
              .map((CustomerContact contact) => contact.toJson())
              .toList(growable: false),
        },
      );

  /// `POST /api/sync/batches/push`，响应含 `acked` / `toAdopt` / `stats`。
  Future<(int, Map<String, dynamic>)> pushBatches(List<CallBatch> batches) =>
      _send(
        'POST',
        SyncProtocol.batchesPushPath,
        body: <String, dynamic>{
          'batches': batches
              .map((CallBatch batch) => batch.toJson())
              .toList(growable: false),
        },
      );

  /// `GET /api/sync/batches/changes`；传入 [since] 时只取之后变更的批次。
  Future<(int, Map<String, dynamic>)> pullBatches({DateTime? since}) => _send(
    'GET',
    SyncProtocol.batchesChangesPath,
    query: since == null
        ? null
        : <String, String>{'since': since.toIso8601String()},
  );

  /// `POST /api/sync/calls/push`，响应含 `acked` / `stats`。
  Future<(int, Map<String, dynamic>)> pushCalls(List<CallLog> calls) => _send(
    'POST',
    SyncProtocol.callsPushPath,
    body: <String, dynamic>{
      'calls': calls
          .map((CallLog call) => call.toJson())
          .toList(growable: false),
    },
  );

  /// 发送任意 JSON 载荷到指定路径（测试脏数据 / 边界用）。
  Future<(int, Map<String, dynamic>)> postRaw(
    String path,
    Map<String, dynamic> body,
  ) => _send('POST', path, body: body);

  /// `GET /api/sync/calls/changes`；传入 [since] 时只取之后变更的通话记录。
  Future<(int, Map<String, dynamic>)> pullCalls({DateTime? since}) => _send(
    'GET',
    SyncProtocol.callsChangesPath,
    query: since == null
        ? null
        : <String, String>{'since': since.toIso8601String()},
  );

  /// 用当前 [token] 建立 WebSocket；未配对时的连接会被服务端拒绝。
  Future<WebSocket> openSocket() => WebSocket.connect(
    '${baseUrl.replaceFirst('http://', 'ws://')}'
    '${SyncProtocol.websocketPath}?token=$token',
  );

  /// 释放底层 HTTP 连接。
  void close() => _client.close(force: true);
}

/// 从响应体的列表字段解析联系人，默认读 `records`（push 可用 `saved` / `toPush`）。
List<CustomerContact> recordsOf(
  Map<String, dynamic> body, [
  String key = 'records',
]) {
  final dynamic raw = body[key];
  if (raw is! List) return <CustomerContact>[];
  return raw
      .whereType<Map<dynamic, dynamic>>()
      .map((Map<dynamic, dynamic> item) {
        final Map<String, dynamic> json = item.map(
          (dynamic field, dynamic value) =>
              MapEntry<String, dynamic>(field.toString(), value),
        );
        return CustomerContact.fromJson(json);
      })
      .toList(growable: false);
}

/// 从响应体的列表字段解析拨号批次，默认读 `batches`（push 可用 `toAdopt`）。
List<CallBatch> batchesOf(Map<String, dynamic> body, [String key = 'batches']) {
  final dynamic raw = body[key];
  if (raw is! List) return <CallBatch>[];
  return raw
      .whereType<Map<dynamic, dynamic>>()
      .map((Map<dynamic, dynamic> item) {
        final Map<String, dynamic> json = item.map(
          (dynamic field, dynamic value) =>
              MapEntry<String, dynamic>(field.toString(), value),
        );
        return CallBatch.fromJson(json);
      })
      .toList(growable: false);
}

/// 从响应体的列表字段解析通话记录，默认读 `calls`。
List<CallLog> callsOf(Map<String, dynamic> body, [String key = 'calls']) {
  final dynamic raw = body[key];
  if (raw is! List) return <CallLog>[];
  return raw
      .whereType<Map<dynamic, dynamic>>()
      .map((Map<dynamic, dynamic> item) {
        final Map<String, dynamic> json = item.map(
          (dynamic field, dynamic value) =>
              MapEntry<String, dynamic>(field.toString(), value),
        );
        return CallLog.fromJson(json);
      })
      .toList(growable: false);
}
