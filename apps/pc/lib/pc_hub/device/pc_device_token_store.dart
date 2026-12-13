import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 32 字节随机设备令牌（hex）。
String generateDeviceToken([Random? random]) {
  final Random source = random ?? Random.secure();
  final StringBuffer buffer = StringBuffer();
  for (int i = 0; i < 32; i++) {
    buffer.write(source.nextInt(256).toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

/// 按设备保存 token；token 与 deviceId 一一对应，用于把 Bearer token
/// 解析成设备身份。禁止把 token 写进注册表 JSON。
abstract class PcHubDeviceTokenStore {
  Future<String> issueToken(String deviceId);
  Future<void> saveToken(String deviceId, String token);
  Future<String?> tokenFor(String deviceId);
  Future<String?> deviceIdForToken(String token);
  Future<void> removeToken(String deviceId);
  Future<void> clear();
}

class InMemoryPcHubDeviceTokenStore implements PcHubDeviceTokenStore {
  final Map<String, String> _byDevice = <String, String>{};

  @override
  Future<String> issueToken(String deviceId) async {
    final String token = generateDeviceToken();
    await saveToken(deviceId, token);
    return token;
  }

  @override
  Future<void> saveToken(String deviceId, String token) async {
    _byDevice[deviceId] = token;
  }

  @override
  Future<String?> tokenFor(String deviceId) async => _byDevice[deviceId];

  @override
  Future<String?> deviceIdForToken(String token) async {
    for (final MapEntry<String, String> entry in _byDevice.entries) {
      if (_constantTimeEquals(entry.value, token)) return entry.key;
    }
    return null;
  }

  @override
  Future<void> removeToken(String deviceId) async {
    _byDevice.remove(deviceId);
  }

  @override
  Future<void> clear() async => _byDevice.clear();
}

class SecurePcHubDeviceTokenStore implements PcHubDeviceTokenStore {
  SecurePcHubDeviceTokenStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const String indexKey = 'pc_hub_device_token_index_v1';
  static const String tokenKeyPrefix = 'pc_hub_device_token_v1_';
  final FlutterSecureStorage _storage;

  String _tokenKey(String deviceId) => '$tokenKeyPrefix$deviceId';

  @override
  Future<String> issueToken(String deviceId) async {
    final String token = generateDeviceToken();
    await saveToken(deviceId, token);
    return token;
  }

  @override
  Future<void> saveToken(String deviceId, String token) async {
    await _storage.write(key: _tokenKey(deviceId), value: token);
    final Set<String> ids = await _loadIndex();
    if (ids.add(deviceId)) {
      await _saveIndex(ids);
    }
  }

  @override
  Future<String?> tokenFor(String deviceId) async {
    try {
      return await _storage.read(key: _tokenKey(deviceId));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String?> deviceIdForToken(String token) async {
    final Set<String> ids = await _loadIndex();
    for (final String deviceId in ids) {
      final String? stored = await tokenFor(deviceId);
      if (stored != null && _constantTimeEquals(stored, token)) {
        return deviceId;
      }
    }
    return null;
  }

  @override
  Future<void> removeToken(String deviceId) async {
    await _storage.delete(key: _tokenKey(deviceId));
    final Set<String> ids = await _loadIndex();
    if (ids.remove(deviceId)) {
      await _saveIndex(ids);
    }
  }

  @override
  Future<void> clear() async {
    final Set<String> ids = await _loadIndex();
    for (final String deviceId in ids) {
      await _storage.delete(key: _tokenKey(deviceId));
    }
    await _storage.delete(key: indexKey);
  }

  Future<Set<String>> _loadIndex() async {
    try {
      final String? raw = await _storage.read(key: indexKey);
      if (raw == null || raw.isEmpty) return <String>{};
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! List) return <String>{};
      return decoded
          .map((dynamic item) => '$item')
          .where((String item) => item.isNotEmpty)
          .toSet();
    } catch (_) {
      return <String>{};
    }
  }

  Future<void> _saveIndex(Set<String> ids) async {
    await _storage.write(key: indexKey, value: jsonEncode(ids.toList()));
  }
}

bool _constantTimeEquals(String a, String b) {
  if (a.length != b.length) return false;
  int diff = 0;
  for (int i = 0; i < a.length; i++) {
    diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return diff == 0;
}
