import 'device_identity.dart';

/// PC 端二维码中的配对信息。
///
/// 只用于填充手机端表单：host + port + 6 位配对码 + PC 身份。
/// 解析后不会自动发起连接，也不会打开外部 URL。
class PairingPayload {
  const PairingPayload({
    required this.serverId,
    required this.name,
    required this.host,
    required this.port,
    required this.code,
  });

  final String serverId;
  final String name;
  final String host;
  final int port;
  final String code;

  static const String scheme = 'autocall';
  static const String action = 'pair';
  static const int version = 1;

  /// 生成二维码内容：
  /// `autocall://pair?serverId=...&name=...&host=...&port=47832&code=123456&v=1`
  String encode() => Uri(
        scheme: scheme,
        host: action,
        queryParameters: <String, String>{
          'serverId': serverId,
          'name': name,
          'host': host,
          'port': '$port',
          'code': code,
          'v': '$version',
        },
      ).toString();

  /// 解析二维码 / 剪贴板内容；格式不合法返回 null，不抛异常。
  static PairingPayload? tryParse(String raw) {
    final String text = raw.trim();
    if (text.isEmpty) return null;

    final Uri? uri = Uri.tryParse(text);
    if (uri == null) return null;
    if (uri.scheme.toLowerCase() != scheme) return null;
    if (uri.host.toLowerCase() != action) return null;

    final Map<String, String> query = uri.queryParameters;
    final String serverId = query['serverId']?.trim() ?? '';
    final String name = query['name']?.trim() ?? '';
    final String host = query['host']?.trim() ?? '';
    final String code = query['code']?.trim() ?? '';
    final int? port = int.tryParse(query['port']?.trim() ?? '');

    if (!isValidDeviceUuid(serverId)) return null;
    if (name.isEmpty || name.length > 60) return null;
    if (!_isValidHost(host)) return null;
    if (port == null || port < 1 || port > 65535) return null;
    if (!RegExp(r'^\d{6}$').hasMatch(code)) return null;

    return PairingPayload(
      serverId: serverId,
      name: name,
      host: host,
      port: port,
      code: code,
    );
  }

  static bool _isValidHost(String host) {
    if (host.isEmpty || host.length > 253) return false;
    if (host.contains('/') || host.contains('?') || host.contains('#')) {
      return false;
    }
    return !host.contains(RegExp(r'\s'));
  }

  @override
  String toString() =>
      'PairingPayload($name @ $host:$port, serverId=$serverId)';
}
