import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../device/pc_device_token_store.dart';

/// WPS 表格接入的本地固定 Token 存储。
///
/// Windows 使用 DPAPI 加密后落盘，不存明文；读取失败按「未启用」处理。
class WpsApiTokenStore {
  WpsApiTokenStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const String tokenKey = 'pc_hub_wps_token_v1';

  final FlutterSecureStorage _storage;

  /// 读取 Token；不存在或为空返回 null（视为未启用 WPS 接入）。
  Future<String?> load() async {
    try {
      final String? token = await _storage.read(key: tokenKey);
      final String trimmed = (token ?? '').trim();
      return trimmed.isEmpty ? null : trimmed;
    } catch (_) {
      return null;
    }
  }

  /// 保存 Token（自动 trim）。
  Future<void> save(String token) async {
    await _storage.write(key: tokenKey, value: token.trim());
  }

  /// 清除 Token（关闭 WPS 接入）。
  Future<void> clear() async {
    await _storage.delete(key: tokenKey);
  }

  /// 生成并保存一个全新 Token，返回新值。
  Future<String> rotate() async {
    final String token = generateDeviceToken();
    await save(token);
    return token;
  }
}
