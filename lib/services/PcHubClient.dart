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
    final bool hasScheme = input.contains('://');
    final Uri? parsed = Uri.tryParse(hasScheme ? input : 'https://$input');
    if (parsed == null || parsed.host.isEmpty) {
      throw const PcHubEndpointException('服务器地址格式不正确');
    }
    return normalize(parsed);
  }

  static Uri normalize(Uri uri) {
    final String scheme = uri.scheme.toLowerCase();
    if (scheme != 'https' && scheme != 'http') {
      throw const PcHubEndpointException('只支持 https 地址');
    }
    if (scheme == 'http' && !isPrivateHost(uri.host)) {
      throw const PcHubEndpointException('公网地址必须使用 https');
    }
    final String path = uri.path == '/' ? '' : _trimSlash(uri.path);
    return Uri(
      scheme: scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: path,
    );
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
    this.serverTime,
  });

  /// PC Hub 判定为“更新”的联系人，手机端应写回本地。
  final List<CustomerSyncRecord> adopt;

  /// PC Hub 本次落库的条数。
  final int savedCount;
  final DateTime? serverTime;
}

/// 手机端访问 PC Hub 的最小接口（便于测试替换）。
abstract class PcHubGateway {
  Uri get baseUri;

  Future<Map<String, dynamic>> health();

  /// 用配对码换取通行证 token。
  Future<String> pair(String pairingCode);

  Future<PcHubChanges> fetchChanges({DateTime? since});

  Future<PcHubPushResult> push(List<CustomerSyncRecord> records);
}

/// 基于 dio 的 PC Hub 客户端：https 走系统证书校验，不额外放宽证书。
class PcHubClient implements PcHubGateway {
  PcHubClient({required Uri baseUri, String? token, Dio? dio})
      : _baseUri = PcHubEndpoint.normalize(baseUri),
        _token = token,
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
  String? _token;

  @override
  Uri get baseUri => _baseUri;

  String? get token => _token;

  Uri _uri(String path, [Map<String, String>? query]) {
    return _baseUri.replace(
      path: '${_baseUri.path}$path',
      queryParameters: query == null || query.isEmpty ? null : query,
    );
  }

  Map<String, String> _authHeaders() => <String, String>{
        if (_token != null && _token!.isNotEmpty)
          'Authorization': 'Bearer $_token',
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
  Future<String> pair(String pairingCode) async {
    try {
      final Response<dynamic> response = await _dio.postUri<dynamic>(
        _uri(SyncProtocol.pairPath),
        data: <String, dynamic>{'pairingCode': pairingCode},
      );
      final Map<String, dynamic> body = _asMap(response.data);
      final String issued = '${body['token'] ?? ''}'.trim();
      if (issued.isEmpty) {
        throw const PcHubException('配对失败：服务器未返回通行证');
      }
      _token = issued;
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
      return PcHubPushResult(
        adopt: _recordsOf(body['toPush']),
        savedCount: _recordsOf(body['saved']).length,
        serverTime: DateTime.tryParse('${body['serverTime'] ?? ''}'),
      );
    } on DioException catch (error) {
      throw _mapDioError(error);
    }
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
