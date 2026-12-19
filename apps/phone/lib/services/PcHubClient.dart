import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:dio/dio.dart';

import 'CustomerSyncService.dart';

/// 服务器地址解析失败（消息可直接展示给用户）。
class PcHubEndpointException implements Exception {
  const PcHubEndpointException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 同步请求失败（消息可直接展示给用户）。
class PcHubException implements Exception {
  const PcHubException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// PC Hub 地址：接受 `host[:port][/path]` 或完整 URL。
///
/// 规则：
/// - 省略协议时默认 `https`；
/// - 公网地址必须 `https`（明文 http 仅允许私有地址/`.local`，用于本地调试）；
/// - 保留路径前缀（反向代理挂在子路径时使用）。
class PcHubEndpoint {
  PcHubEndpoint._();

  static Uri parse(String raw) {
    final String input = raw.trim();
    if (input.isEmpty) {
      throw const PcHubEndpointException('请填写服务器地址，例如 pchub.example.com');
    }
    // 二维码 / 剪贴板里的配对串只用于填表；解析后仍按普通地址连接。
    final PairingPayload? pairing = PairingPayload.tryParse(input);
    if (pairing != null) {
      return normalize(
        Uri(scheme: 'http', host: pairing.host, port: pairing.port),
      );
    }
    final bool hasScheme = input.contains('://');
    Uri? parsed;
    if (hasScheme) {
      parsed = Uri.tryParse(input);
    } else {
      // 局域网主机默认 http + 47832；公网域名默认 https + 443。
      const String localScheme = 'http';
      final Uri? probe = Uri.tryParse('$localScheme://$input');
      final bool local =
          probe != null && probe.host.isNotEmpty && isPrivateHost(probe.host);
      parsed = Uri.tryParse('${local ? localScheme : 'https'}://$input');
    }
    if (parsed == null || parsed.host.isEmpty) {
      throw const PcHubEndpointException('服务器地址格式不正确');
    }
    return normalize(parsed);
  }

  /// 把用户输入整理成可连接的完整地址（设置页 helper / 测试使用）。
  static String formatServerUrl(String raw) => parse(raw).toString();

  /// 界面上展示的纯地址：不含协议与默认端口。
  static String displayAddress(Uri uri) => uri.host;

  static Uri normalize(Uri uri) {
    final String scheme = uri.scheme.toLowerCase();
    if (scheme != 'https' && scheme != 'http') {
      throw const PcHubEndpointException('只支持 https 地址');
    }
    if (scheme == 'http' && !isPrivateHost(uri.host)) {
      throw const PcHubEndpointException('公网地址必须使用 https');
    }
    final String path = uri.path == '/' ? '' : _trimSlash(uri.path);
    final int? port = uri.hasPort
        ? uri.port
        : (scheme == 'http' && isPrivateHost(uri.host)
            ? SyncProtocol.defaultPort
            : null);
    return Uri(scheme: scheme, host: uri.host, port: port, path: path);
  }

  static String _trimSlash(String path) =>
      path.endsWith('/') ? path.substring(0, path.length - 1) : path;

  /// 私有/本机地址：IPv4 私网、IPv6 本机/ULA/链路本地、`.local`、localhost。
  static bool isPrivateHost(String host) {
    final String name = host.toLowerCase();
    if (name == 'localhost') return true; // ALLOW-LOCALHOST
    if (name.endsWith('.local')) return true; // ALLOW-LOCALHOST
    if (name.contains(':')) {
      return name == '::1' ||
          name.startsWith('fc') ||
          name.startsWith('fd') ||
          name.startsWith('fe8') ||
          name.startsWith('fe9') ||
          name.startsWith('fea') ||
          name.startsWith('feb');
    }
    final List<String> parts = name.split('.');
    if (parts.length != 4) return false;
    final List<int> nums = <int>[];
    for (final String part in parts) {
      final int? value = int.tryParse(part);
      if (value == null || value < 0 || value > 255) return false;
      nums.add(value);
    }
    if (nums[0] == 10 || nums[0] == 127) return true;
    if (nums[0] == 192 && nums[1] == 168) return true;
    if (nums[0] == 169 && nums[1] == 254) return true;
    if (nums[0] == 172 && nums[1] >= 16 && nums[1] <= 31) return true;
    return false;
  }
}

/// 配对后得到的连接凭据。
class PcHubCredentials {
  const PcHubCredentials({required this.baseUri, required this.token});

  final Uri baseUri;
  final String token;
}

/// 一次增量拉取的结果。
class PcHubChanges {
  const PcHubChanges({required this.records, this.serverTime});

  final List<CustomerSyncRecord> records;
  final DateTime? serverTime;
}

/// 一次推送的结果。
class PcHubPushResult {
  const PcHubPushResult({
    required this.adopt,
    required this.savedCount,
    this.ackedUids = const <String>{},
    this.rejected = const <SyncRejection>[],
    this.serverTime,
  });

  /// PC Hub 判定为“更新”的联系人，手机端应写回本地。
  final List<CustomerSyncRecord> adopt;

  /// PC Hub 本次落库的条数。
  final int savedCount;

  /// PC 已确认接收的记录 UID；只有这些才能从待推送队列清除。
  final Set<String> ackedUids;

  /// PC 收到但未能入库的条目；这些同样必须离开待推送队列，否则会无限重推。
  final List<SyncRejection> rejected;
  final DateTime? serverTime;
}

/// 一次批次增量拉取的结果。
class PcHubBatchChanges {
  const PcHubBatchChanges({required this.batches, this.serverTime});

  final List<CallBatch> batches;
  final DateTime? serverTime;
}

/// 一次批次推送的结果。
class PcHubBatchPushResult {
  const PcHubBatchPushResult({
    required this.savedCount,
    this.ackedIds = const <String>{},
    this.rejected = const <SyncRejection>[],
    this.adopt = const <CallBatch>[],
    this.serverTime,
  });

  /// PC Hub 本次落库的批次条数。
  final int savedCount;

  /// PC 已确认接收的 recordId。
  final Set<String> ackedIds;

  /// PC 收到但未能入库的条目。
  final List<SyncRejection> rejected;

  /// PC 端版本更新、手机应写回本地的批次。
  final List<CallBatch> adopt;
  final DateTime? serverTime;
}

/// 一次通话记录增量拉取的结果。
class PcHubCallLogChanges {
  const PcHubCallLogChanges({required this.calls, this.serverTime});

  final List<CallLog> calls;
  final DateTime? serverTime;
}

/// 一次通话记录推送的结果。
class PcHubCallLogPushResult {
  const PcHubCallLogPushResult({
    required this.savedCount,
    this.ackedIds = const <String>{},
    this.rejected = const <SyncRejection>[],
    this.serverTime,
  });

  /// PC Hub 本次新增落库的通话记录条数。
  final int savedCount;

  /// PC 已确认接收的 recordId。
  final Set<String> ackedIds;

  /// PC 收到但未能入库的条目。
  final List<SyncRejection> rejected;
  final DateTime? serverTime;
}

/// 手机端访问 PC Hub 的最小接口（便于测试替换）。
abstract class PcHubGateway {
  Uri get baseUri;

  Future<Map<String, dynamic>> health();

  /// 用配对码换取通行证 token。
  ///
  /// 局域网发现结果带 [discoveryToken] 时可不填 6 位配对码，
  /// 但仍需电脑端人工同意首次连接。
  Future<String> pair(String pairingCode, {String? discoveryToken});

  Future<PcHubChanges> fetchChanges({DateTime? since});

  Future<PcHubPushResult> push(List<CustomerSyncRecord> records);
}

/// 拨号批次独立同步通道（与客户同步互不混用）。
abstract class PcHubBatchGateway {
  Future<PcHubBatchPushResult> pushBatches(List<CallBatch> batches);

  Future<PcHubBatchChanges> fetchBatchChanges({DateTime? since});
}

/// 通话记录独立同步通道（事件型：并集去重，不覆盖事实）。
abstract class PcHubCallLogGateway {
  Future<PcHubCallLogPushResult> pushCallLogs(List<CallLog> calls);

  Future<PcHubCallLogChanges> fetchCallLogChanges({DateTime? since});
}

/// 基于 dio 的 PC Hub 客户端：https 走系统证书校验，不额外放宽证书。
class PcHubClient
    implements PcHubGateway, PcHubBatchGateway, PcHubCallLogGateway {
  PcHubClient({
    required Uri baseUri,
    String? token,
    String? deviceId,
    this.deviceName = '我的手机',
    this.platform = '',
    this.appVersion = '',
    this.deviceModel = '',
    this.systemVersion = '',
    this.batteryLevel,
    Dio? dio,
  })  : _baseUri = PcHubEndpoint.normalize(baseUri),
        _token = token,
        _deviceId = deviceId ?? generateDeviceUuidV4(),
        _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 10),
                sendTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(seconds: 30),
                responseType: ResponseType.json,
              ),
            );

  final Uri _baseUri;
  final Dio _dio;
  final String _deviceId;
  String? _token;

  String? serverDeviceId;
  String? serverName;

  final String deviceName;
  final String platform;
  final String appVersion;
  final String deviceModel;
  final String systemVersion;
  final int? batteryLevel;

  @override
  Uri get baseUri => _baseUri;

  String? get token => _token;

  String get deviceId => _deviceId;

  Uri _uri(String path, [Map<String, String>? query]) {
    return _baseUri.replace(
      path: '${_baseUri.path}$path',
      queryParameters: query == null || query.isEmpty ? null : query,
    );
  }

  Map<String, String> _authHeaders() => <String, String>{
        if (_token != null && _token!.isNotEmpty)
          'Authorization': 'Bearer $_token',
        SyncProtocol.deviceIdHeader: _deviceId,
      };

  @override
  Future<Map<String, dynamic>> health() async {
    try {
      final Response<dynamic> response = await _dio.getUri<dynamic>(
        _uri(SyncProtocol.healthPath),
        options: Options(headers: _authHeaders()),
      );
      return _asMap(response.data);
    } on DioException catch (error) {
      throw _mapDioError(error);
    }
  }

  @override
  Future<String> pair(String pairingCode, {String? discoveryToken}) async {
    try {
      final String code = pairingCode.trim();
      final String hint = (discoveryToken ?? '').trim();
      final Response<dynamic> response = await _dio.postUri<dynamic>(
        _uri(SyncProtocol.pairPath),
        data: <String, dynamic>{
          if (code.isNotEmpty) 'pairingCode': code,
          if (hint.isNotEmpty) 'discoveryToken': hint,
          'deviceId': _deviceId,
          'deviceName': deviceName,
          'platform': platform,
          'appVersion': appVersion,
          'deviceModel': deviceModel,
          'systemVersion': systemVersion,
          if (batteryLevel != null) 'batteryLevel': batteryLevel,
        },
      );
      final Map<String, dynamic> body = _asMap(response.data);
      final String issued = '${body['token'] ?? ''}'.trim();
      if (issued.isEmpty) {
        throw const PcHubException('配对失败：服务器未返回通行证');
      }
      _token = issued;
      serverDeviceId = '${body['serverId'] ?? ''}'.trim();
      serverName = '${body['serverName'] ?? ''}'.trim();
      return issued;
    } on DioException catch (error) {
      throw _mapDioError(error);
    }
  }

  @override
  Future<PcHubChanges> fetchChanges({DateTime? since}) async {
    try {
      final Response<dynamic> response = await _dio.getUri<dynamic>(
        _uri(
          SyncProtocol.changesPath,
          since == null
              ? null
              : <String, String>{'since': since.toUtc().toIso8601String()},
        ),
        options: Options(headers: _authHeaders()),
      );
      final Map<String, dynamic> body = _asMap(response.data);
      return PcHubChanges(
        records: _recordsOf(body['records']),
        serverTime: DateTime.tryParse('${body['serverTime'] ?? ''}'),
      );
    } on DioException catch (error) {
      throw _mapDioError(error);
    }
  }

  @override
  Future<PcHubPushResult> push(List<CustomerSyncRecord> records) async {
    try {
      final Response<dynamic> response = await _dio.postUri<dynamic>(
        _uri(SyncProtocol.pushPath),
        data: <String, dynamic>{
          'records': records
              .map((CustomerSyncRecord record) => record.toJson())
              .toList(growable: false),
        },
        options: Options(headers: _authHeaders()),
      );
      final Map<String, dynamic> body = _asMap(response.data);
      final SyncAck ack = SyncAck.fromJson(body);
      return PcHubPushResult(
        adopt: _recordsOf(body['toPush']),
        savedCount: _recordsOf(body['saved']).length,
        ackedUids:
            (ack.acked[SyncProtocol.entityContact] ?? const <String>[]).toSet(),
        rejected: ack.rejected,
        serverTime: DateTime.tryParse('${body['serverTime'] ?? ''}'),
      );
    } on DioException catch (error) {
      throw _mapDioError(error);
    }
  }

  @override
  Future<PcHubBatchPushResult> pushBatches(List<CallBatch> batches) async {
    try {
      final Response<dynamic> response = await _dio.postUri<dynamic>(
        _uri(SyncProtocol.batchesPushPath),
        data: <String, dynamic>{
          'batches': batches
              .map((CallBatch batch) => batch.toJson())
              .toList(growable: false),
        },
        options: Options(headers: _authHeaders()),
      );
      final Map<String, dynamic> body = _asMap(response.data);
      final SyncAck ack = SyncAck.fromJson(body);
      final Map<String, dynamic> stats = body['stats'] is Map
          ? Map<String, dynamic>.from(body['stats'] as Map)
          : const <String, dynamic>{};
      return PcHubBatchPushResult(
        savedCount: ((stats['inserted'] as num?)?.toInt() ?? 0) +
            ((stats['updated'] as num?)?.toInt() ?? 0),
        ackedIds: (ack.acked[SyncProtocol.entityCallBatch] ?? const <String>[])
            .toSet(),
        rejected: ack.rejected,
        adopt: _batchesOf(body['toAdopt']),
        serverTime: DateTime.tryParse('${body['serverTime'] ?? ''}'),
      );
    } on DioException catch (error) {
      throw _mapDioError(error);
    }
  }

  @override
  Future<PcHubBatchChanges> fetchBatchChanges({DateTime? since}) async {
    try {
      final Response<dynamic> response = await _dio.getUri<dynamic>(
        _uri(
          SyncProtocol.batchesChangesPath,
          since == null
              ? null
              : <String, String>{'since': since.toUtc().toIso8601String()},
        ),
        options: Options(headers: _authHeaders()),
      );
      final Map<String, dynamic> body = _asMap(response.data);
      return PcHubBatchChanges(
        batches: _batchesOf(body['batches']),
        serverTime: DateTime.tryParse('${body['serverTime'] ?? ''}'),
      );
    } on DioException catch (error) {
      throw _mapDioError(error);
    }
  }

  @override
  Future<PcHubCallLogPushResult> pushCallLogs(List<CallLog> calls) async {
    try {
      final Response<dynamic> response = await _dio.postUri<dynamic>(
        _uri(SyncProtocol.callsPushPath),
        data: <String, dynamic>{
          'calls': calls
              .map((CallLog call) => call.toJson())
              .toList(growable: false),
        },
        options: Options(headers: _authHeaders()),
      );
      final Map<String, dynamic> body = _asMap(response.data);
      final SyncAck ack = SyncAck.fromJson(body);
      final Map<String, dynamic> stats = body['stats'] is Map
          ? Map<String, dynamic>.from(body['stats'] as Map)
          : const <String, dynamic>{};
      return PcHubCallLogPushResult(
        savedCount: (stats['inserted'] as num?)?.toInt() ?? 0,
        ackedIds:
            (ack.acked[SyncProtocol.entityCallLog] ?? const <String>[]).toSet(),
        rejected: ack.rejected,
        serverTime: DateTime.tryParse('${body['serverTime'] ?? ''}'),
      );
    } on DioException catch (error) {
      throw _mapDioError(error);
    }
  }

  @override
  Future<PcHubCallLogChanges> fetchCallLogChanges({DateTime? since}) async {
    try {
      final Response<dynamic> response = await _dio.getUri<dynamic>(
        _uri(
          SyncProtocol.callsChangesPath,
          since == null
              ? null
              : <String, String>{'since': since.toUtc().toIso8601String()},
        ),
        options: Options(headers: _authHeaders()),
      );
      final Map<String, dynamic> body = _asMap(response.data);
      return PcHubCallLogChanges(
        calls: _callsOf(body['calls']),
        serverTime: DateTime.tryParse('${body['serverTime'] ?? ''}'),
      );
    } on DioException catch (error) {
      throw _mapDioError(error);
    }
  }

  static List<CallLog> _callsOf(dynamic raw) {
    if (raw is! List) return <CallLog>[];
    final List<CallLog> result = <CallLog>[];
    for (final dynamic item in raw) {
      if (item is! Map) continue;
      result.add(
        CallLog.fromJson(
          item.map(
            (dynamic key, dynamic value) =>
                MapEntry<String, dynamic>(key.toString(), value),
          ),
        ),
      );
    }
    return result;
  }

  static List<CallBatch> _batchesOf(dynamic raw) {
    if (raw is! List) return <CallBatch>[];
    final List<CallBatch> result = <CallBatch>[];
    for (final dynamic item in raw) {
      if (item is! Map) continue;
      result.add(
        CallBatch.fromJson(
          item.map(
            (dynamic key, dynamic value) =>
                MapEntry<String, dynamic>(key.toString(), value),
          ),
        ),
      );
    }
    return result;
  }

  static Map<String, dynamic> _asMap(dynamic raw) {
    if (raw is Map) {
      return raw.map(
        (dynamic key, dynamic value) =>
            MapEntry<String, dynamic>(key.toString(), value),
      );
    }
    throw const PcHubException('服务器返回格式不正确');
  }

  static List<CustomerSyncRecord> _recordsOf(dynamic raw) {
    if (raw is! List) return <CustomerSyncRecord>[];
    final List<CustomerSyncRecord> result = <CustomerSyncRecord>[];
    for (final dynamic item in raw) {
      if (item is! Map) continue;
      result.add(
        CustomerSyncRecord.fromJson(
          item.map(
            (dynamic key, dynamic value) =>
                MapEntry<String, dynamic>(key.toString(), value),
          ),
        ),
      );
    }
    return result;
  }

  static PcHubException _mapDioError(DioException error) {
    final int? status = error.response?.statusCode;
    final dynamic raw = error.response?.data;
    final String code = raw is Map ? '${raw['error'] ?? ''}' : '';
    if (code == 'device_blacklisted') {
      return PcHubException('该电脑已在黑名单中被拒绝', statusCode: status);
    }
    if (code == 'device_rejected') {
      return PcHubException('电脑端拒绝了本次连接', statusCode: status);
    }
    if (code == 'authorization_timeout') {
      return PcHubException('等待电脑端授权超时，请重试', statusCode: status);
    }
    if (code == 'device_id_required') {
      return PcHubException('设备身份缺失，请重启应用后重试', statusCode: status);
    }
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return const PcHubException('连接超时，请检查网络或服务器地址');
      case DioExceptionType.badCertificate:
        return const PcHubException('证书校验失败，请确认域名与证书一致');
      case DioExceptionType.connectionError:
        return const PcHubException('无法连接服务器，请检查地址与网络');
      case DioExceptionType.badResponse:
        if (status == 401) {
          return PcHubException('配对码不正确或通行证已失效', statusCode: status);
        }
        if (status == 404) {
          return PcHubException('接口不存在，请检查反向代理路径', statusCode: status);
        }
        return PcHubException('服务器返回错误($status)', statusCode: status);
      default:
        return PcHubException('网络请求失败：${error.message ?? '未知错误'}');
    }
  }
}
