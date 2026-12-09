import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 本地保存的 PC Hub 连接配置。
///
/// 地址与同步时间不属于机密，存 `SharedPreferences`；
/// 通行证 token 必须存系统安全存储（规则禁止明文落盘）。
class PcHubSettings {
  const PcHubSettings({this.baseUrl, this.token, this.lastSyncAt});

  final String? baseUrl;
  final String? token;
  final DateTime? lastSyncAt;

  bool get paired =>
      baseUrl != null &&
      baseUrl!.isNotEmpty &&
      token != null &&
      token!.isNotEmpty;

  Uri? get baseUri => baseUrl == null ? null : Uri.tryParse(baseUrl!);
}

class PcHubSettingsStore {
  PcHubSettingsStore({
    FlutterSecureStorage? secureStorage,
    Future<SharedPreferences> Function()? preferences,
  })  : _secure = secureStorage ?? const FlutterSecureStorage(),
        _preferences = preferences ?? SharedPreferences.getInstance;

  static const String _keyBaseUrl = 'pc_hub_base_url';
  static const String _keyLastSync = 'pc_hub_last_sync_at';
  static const String _credentialKey = 'pc_hub_credential_v1';

  final FlutterSecureStorage _secure;
  final Future<SharedPreferences> Function() _preferences;

  Future<PcHubSettings> load() async {
    final SharedPreferences prefs = await _preferences();
    final String? stored = await _secure.read(key: _credentialKey);
    return PcHubSettings(
      baseUrl: prefs.getString(_keyBaseUrl),
      token: stored,
      lastSyncAt:
          DateTime.tryParse(prefs.getString(_keyLastSync) ?? '')?.toLocal(),
    );
  }

  Future<void> saveEndpoint(Uri uri) async {
    final SharedPreferences prefs = await _preferences();
    await prefs.setString(_keyBaseUrl, uri.toString());
  }

  Future<void> saveToken(String token) =>
      _secure.write(key: _credentialKey, value: token);

  Future<void> saveLastSyncAt(DateTime? at) async {
    final SharedPreferences prefs = await _preferences();
    if (at == null) {
      await prefs.remove(_keyLastSync);
    } else {
      await prefs.setString(_keyLastSync, at.toUtc().toIso8601String());
    }
  }

  Future<void> clear() async {
    final SharedPreferences prefs = await _preferences();
    await prefs.remove(_keyBaseUrl);
    await prefs.remove(_keyLastSync);
    await _secure.delete(key: _credentialKey);
  }
}
