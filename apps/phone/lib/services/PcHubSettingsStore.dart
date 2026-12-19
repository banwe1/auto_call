import 'dart:convert';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 业务数据同步模式：自动（广播 + 定时自动同步）与手动（仅手动 / 强制时同步）。
enum PcHubSyncMode { auto, manual }

/// 解析持久化 / 网络传输的同步模式字符串；非法值回退手动（默认）。
PcHubSyncMode parsePcHubSyncMode(String? raw) =>
    (raw ?? '').trim().toLowerCase() == SyncProtocol.syncModeAuto
        ? PcHubSyncMode.auto
        : PcHubSyncMode.manual;

/// 同步模式转网络传输字符串。
String pcHubSyncModeToWire(PcHubSyncMode mode) => mode == PcHubSyncMode.auto
    ? SyncProtocol.syncModeAuto
    : SyncProtocol.syncModeManual;

/// 手机端本机身份：UUID 持久化，名称可编辑。
class PcHubDeviceIdentity {
  const PcHubDeviceIdentity({required this.deviceId, required this.name});

  final String deviceId;
  final String name;
}

/// 最近使用过的电脑（只存名称/地址，不存通行证）。
class PcHubRecentServer {
  const PcHubRecentServer({
    required this.name,
    required this.baseUrl,
    required this.lastUsedAt,
    this.serverId,
  });

  final String name;
  final String baseUrl;
  final DateTime lastUsedAt;
  final String? serverId;

  Uri? get uri => Uri.tryParse(baseUrl);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'name': name,
        'baseUrl': baseUrl,
        'lastUsedAt': lastUsedAt.toUtc().toIso8601String(),
        if (serverId != null && serverId!.isNotEmpty) 'serverId': serverId,
      };

  static PcHubRecentServer? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final String baseUrl = '${raw['baseUrl'] ?? ''}'.trim();
    final Uri? uri = Uri.tryParse(baseUrl);
    if (uri == null || uri.host.isEmpty) return null;
    final String storedName = '${raw['name'] ?? ''}'.trim();
    final String storedId = '${raw['serverId'] ?? ''}'.trim();
    return PcHubRecentServer(
      name: storedName.isEmpty ? uri.host : storedName,
      baseUrl: baseUrl,
      lastUsedAt: DateTime.tryParse('${raw['lastUsedAt'] ?? ''}')?.toLocal() ??
          DateTime.fromMillisecondsSinceEpoch(0),
      serverId: storedId.isEmpty ? null : storedId,
    );
  }
}

/// 手机端本地拉黑的电脑；命中后连接前直接提示，不再发起配对。
class PcHubBlacklistedServer {
  const PcHubBlacklistedServer({
    required this.name,
    required this.host,
    required this.baseUrl,
    required this.blockedAt,
    this.serverId,
  });

  final String name;
  final String host;
  final String baseUrl;
  final DateTime blockedAt;
  final String? serverId;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'name': name,
        'host': host,
        'baseUrl': baseUrl,
        'blockedAt': blockedAt.toUtc().toIso8601String(),
        if (serverId != null && serverId!.isNotEmpty) 'serverId': serverId,
      };

  static PcHubBlacklistedServer? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final String baseUrl = '${raw['baseUrl'] ?? ''}'.trim();
    final Uri? uri = Uri.tryParse(baseUrl);
    final String storedHost = '${raw['host'] ?? ''}'.trim();
    final String host = storedHost.isNotEmpty ? storedHost : (uri?.host ?? '');
    if (baseUrl.isEmpty && host.isEmpty) return null;
    final String storedName = '${raw['name'] ?? ''}'.trim();
    final String storedId = '${raw['serverId'] ?? ''}'.trim();
    return PcHubBlacklistedServer(
      name: storedName.isEmpty ? (host.isEmpty ? '电脑' : host) : storedName,
      host: host,
      baseUrl: baseUrl,
      blockedAt: DateTime.tryParse('${raw['blockedAt'] ?? ''}')?.toLocal() ??
          DateTime.fromMillisecondsSinceEpoch(0),
      serverId: storedId.isEmpty ? null : storedId,
    );
  }
}

/// 本地保存的 PC Hub 连接配置。
///
/// 地址与同步时间不属于机密，存 `SharedPreferences`；
/// 通行证 token 必须存系统安全存储（规则禁止明文落盘）。
class PcHubSettings {
  const PcHubSettings({
    this.baseUrl,
    this.token,
    this.lastSyncAt,
    this.serverDeviceId,
    this.serverName,
    this.syncMode = PcHubSyncMode.manual,
    this.syncModeVersion = 0,
  });

  final String? baseUrl;
  final String? token;
  final DateTime? lastSyncAt;
  final String? serverDeviceId;
  final String? serverName;

  /// 业务数据同步模式，默认手动。
  final PcHubSyncMode syncMode;

  /// 模式版本（毫秒时间戳），用于两端按“最新生效”合并。
  final int syncModeVersion;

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
  static const String _keyServerDeviceId = 'pc_hub_server_device_id_v1';
  static const String _keyServerName = 'pc_hub_server_name_v1';
  static const String _keyDeviceId = 'pc_hub_device_id_v1';
  static const String _keyDeviceName = 'pc_hub_device_name';
  static const String _keyRecentServers = 'pc_hub_recent_servers_v1';
  static const String _keyBlacklist = 'pc_hub_blacklist_v1';
  static const String _keySyncMode = 'pc_hub_sync_mode_v1';
  static const String _keySyncModeVersion = 'pc_hub_sync_mode_version_v1';
  static const String _credentialKey = 'pc_hub_credential_v1';
  static const int _maxRecent = 20;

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
      serverDeviceId: prefs.getString(_keyServerDeviceId),
      serverName: prefs.getString(_keyServerName),
      syncMode: parsePcHubSyncMode(prefs.getString(_keySyncMode)),
      syncModeVersion: prefs.getInt(_keySyncModeVersion) ?? 0,
    );
  }

  /// 读取本机身份；不存在/损坏时生成并保存 UUID。
  Future<PcHubDeviceIdentity> loadIdentity() async {
    final SharedPreferences prefs = await _preferences();
    String deviceId = prefs.getString(_keyDeviceId) ?? '';
    if (!isValidDeviceUuid(deviceId)) {
      deviceId = generateDeviceUuidV4();
      await prefs.setString(_keyDeviceId, deviceId);
    }
    final String name = (prefs.getString(_keyDeviceName) ?? '').trim();
    return PcHubDeviceIdentity(
      deviceId: deviceId,
      name: name.isEmpty ? '我的手机' : name,
    );
  }

  Future<void> saveIdentityName(String name) async {
    final SharedPreferences prefs = await _preferences();
    final String cleaned = name.trim();
    if (cleaned.isEmpty) {
      await prefs.remove(_keyDeviceName);
    } else {
      await prefs.setString(_keyDeviceName, cleaned);
    }
  }

  Future<void> saveEndpoint(
    Uri uri, {
    String? serverDeviceId,
    String? serverName,
  }) async {
    final SharedPreferences prefs = await _preferences();
    await prefs.setString(_keyBaseUrl, uri.toString());
    if (serverDeviceId == null || serverDeviceId.isEmpty) {
      await prefs.remove(_keyServerDeviceId);
    } else {
      await prefs.setString(_keyServerDeviceId, serverDeviceId);
    }
    if (serverName == null || serverName.isEmpty) {
      await prefs.remove(_keyServerName);
    } else {
      await prefs.setString(_keyServerName, serverName);
    }
  }

  Future<void> saveToken(String token) =>
      _secure.write(key: _credentialKey, value: token);

  /// 持久化同步模式；[version] 为空时保持已有版本不变。
  Future<void> saveSyncMode(PcHubSyncMode mode, {int? version}) async {
    final SharedPreferences prefs = await _preferences();
    await prefs.setString(_keySyncMode, pcHubSyncModeToWire(mode));
    if (version != null) {
      await prefs.setInt(_keySyncModeVersion, version);
    }
  }

  Future<void> saveLastSyncAt(DateTime? at) async {
    final SharedPreferences prefs = await _preferences();
    if (at == null) {
      await prefs.remove(_keyLastSync);
    } else {
      await prefs.setString(_keyLastSync, at.toUtc().toIso8601String());
    }
  }

  /// 只重置同步游标，不清业务数据与配对信息。
  Future<void> resetSyncState() async {
    final SharedPreferences prefs = await _preferences();
    await prefs.remove(_keyLastSync);
  }

  /// 最近使用：按 serverId 优先去重，最多 20 条，最新在前。
  Future<List<PcHubRecentServer>> loadRecentServers() async {
    final SharedPreferences prefs = await _preferences();
    return _decodeList(
      prefs.getString(_keyRecentServers),
      PcHubRecentServer.fromJson,
    );
  }

  Future<void> rememberServer(
    Uri uri, {
    String? serverDeviceId,
    String? serverName,
  }) async {
    final String id = (serverDeviceId ?? '').trim();
    final String baseUrl = uri.toString();
    final List<PcHubRecentServer> list = await loadRecentServers();
    list.removeWhere(
      (PcHubRecentServer item) =>
          (id.isNotEmpty && item.serverId == id) || item.baseUrl == baseUrl,
    );
    list.insert(
      0,
      PcHubRecentServer(
        name: (serverName ?? '').trim().isEmpty
            ? (uri.host.isEmpty ? '电脑' : uri.host)
            : serverName!.trim(),
        baseUrl: baseUrl,
        lastUsedAt: DateTime.now(),
        serverId: id.isEmpty ? null : id,
      ),
    );
    if (list.length > _maxRecent) list.removeRange(_maxRecent, list.length);
    await _writeList(
      _keyRecentServers,
      list.map((PcHubRecentServer item) => item.toJson()).toList(),
    );
  }

  Future<void> removeRecentServer({
    String? serverDeviceId,
    String? baseUrl,
  }) async {
    final String id = (serverDeviceId ?? '').trim();
    final String url = (baseUrl ?? '').trim();
    final List<PcHubRecentServer> list = await loadRecentServers();
    final int before = list.length;
    list.removeWhere(
      (PcHubRecentServer item) =>
          (id.isNotEmpty && item.serverId == id) ||
          (url.isNotEmpty && item.baseUrl == url),
    );
    if (list.length != before) {
      await _writeList(
        _keyRecentServers,
        list.map((PcHubRecentServer item) => item.toJson()).toList(),
      );
    }
  }

  Future<List<PcHubBlacklistedServer>> loadBlacklistedServers() async {
    final SharedPreferences prefs = await _preferences();
    return _decodeList(
      prefs.getString(_keyBlacklist),
      PcHubBlacklistedServer.fromJson,
    );
  }

  Future<bool> isServerBlacklisted({
    String? serverDeviceId,
    String? host,
    String? baseUrl,
  }) async {
    final List<PcHubBlacklistedServer> list = await loadBlacklistedServers();
    return list.any(
      (PcHubBlacklistedServer item) => _matchesBlacklist(
        item,
        serverDeviceId: serverDeviceId,
        host: host,
        baseUrl: baseUrl,
      ),
    );
  }

  Future<void> blockServer(
    Uri uri, {
    String? serverDeviceId,
    String? serverName,
  }) async {
    final String id = (serverDeviceId ?? '').trim();
    final String baseUrl = uri.toString();
    final List<PcHubBlacklistedServer> list = await loadBlacklistedServers();
    list.removeWhere(
      (PcHubBlacklistedServer item) =>
          (id.isNotEmpty && item.serverId == id) ||
          (baseUrl.isNotEmpty && item.baseUrl == baseUrl) ||
          (uri.host.isNotEmpty && item.host == uri.host),
    );
    list.insert(
      0,
      PcHubBlacklistedServer(
        name: (serverName ?? '').trim().isEmpty
            ? (uri.host.isEmpty ? '电脑' : uri.host)
            : serverName!.trim(),
        host: uri.host,
        baseUrl: baseUrl,
        blockedAt: DateTime.now(),
        serverId: id.isEmpty ? null : id,
      ),
    );
    await _writeList(
      _keyBlacklist,
      list.map((PcHubBlacklistedServer item) => item.toJson()).toList(),
    );
    await removeRecentServer(serverDeviceId: id, baseUrl: baseUrl);
  }

  Future<void> unblockServer({
    String? serverDeviceId,
    String? host,
    String? baseUrl,
  }) async {
    final List<PcHubBlacklistedServer> list = await loadBlacklistedServers();
    final int before = list.length;
    list.removeWhere(
      (PcHubBlacklistedServer item) => _matchesBlacklist(
        item,
        serverDeviceId: serverDeviceId,
        host: host,
        baseUrl: baseUrl,
      ),
    );
    if (list.length != before) {
      await _writeList(
        _keyBlacklist,
        list.map((PcHubBlacklistedServer item) => item.toJson()).toList(),
      );
    }
  }

  /// 清空当前配对信息；按设计要求保留历史设备与黑名单。
  Future<void> clear() async {
    final SharedPreferences prefs = await _preferences();
    await prefs.remove(_keyBaseUrl);
    await prefs.remove(_keyLastSync);
    await prefs.remove(_keyServerDeviceId);
    await prefs.remove(_keyServerName);
    await prefs.remove(_keySyncMode);
    await prefs.remove(_keySyncModeVersion);
    await _secure.delete(key: _credentialKey);
  }

  static bool _matchesBlacklist(
    PcHubBlacklistedServer item, {
    String? serverDeviceId,
    String? host,
    String? baseUrl,
  }) {
    final String id = (serverDeviceId ?? '').trim();
    final String targetHost = (host ?? '').trim();
    final String url = (baseUrl ?? '').trim();
    return (id.isNotEmpty && item.serverId != null && item.serverId == id) ||
        (targetHost.isNotEmpty && item.host == targetHost) ||
        (url.isNotEmpty && item.baseUrl == url);
  }

  static List<T> _decodeList<T>(
    String? raw,
    T? Function(dynamic item) decode,
  ) {
    if (raw == null || raw.trim().isEmpty) return <T>[];
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! List) return <T>[];
      return decoded
          .map(decode)
          .where((T? item) => item != null)
          .cast<T>()
          .toList();
    } catch (_) {
      return <T>[];
    }
  }

  Future<void> _writeList(String key, List<Map<String, dynamic>> list) async {
    final SharedPreferences prefs = await _preferences();
    await prefs.setString(key, jsonEncode(list));
  }
}
