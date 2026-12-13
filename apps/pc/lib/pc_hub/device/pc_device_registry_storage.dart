import 'dart:convert';
import 'dart:io';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'pc_device_registry.dart';

/// 内存实现：测试默认使用。
class InMemoryPcHubDeviceRegistryStorage
    implements PcHubDeviceRegistryStorage {
  PcHubDeviceRegistrySnapshot? snapshot;
  int saves = 0;

  @override
  Future<PcHubDeviceRegistrySnapshot?> load() async => snapshot;

  @override
  Future<void> save(PcHubDeviceRegistrySnapshot value) async {
    snapshot = value;
    saves++;
  }
}

/// 文件实现：`.tmp` 写入后替换，避免半截 JSON。
class FilePcHubDeviceRegistryStorage implements PcHubDeviceRegistryStorage {
  FilePcHubDeviceRegistryStorage(this.file);

  final File file;

  @override
  Future<PcHubDeviceRegistrySnapshot?> load() async {
    if (!await file.exists()) return null;
    final String text = await file.readAsString();
    if (text.trim().isEmpty) return null;
    final dynamic decoded = jsonDecode(text);
    if (decoded is! Map) return null;
    return PcHubDeviceRegistrySnapshot.tryFromJson(
      decoded.map(
        (dynamic key, dynamic value) =>
            MapEntry<String, dynamic>(key.toString(), value),
      ),
    );
  }

  @override
  Future<void> save(PcHubDeviceRegistrySnapshot snapshot) async {
    final Directory parent = file.parent;
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }
    final File temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(snapshot.toJson()), flush: true);
    if (await file.exists()) {
      await file.delete();
    }
    await temp.rename(file.path);
  }
}

/// 本机 UUID 的 secure storage 镜像实现。
class InMemoryPcHubIdentityMirror implements PcHubIdentityMirror {
  String? deviceId;

  @override
  Future<String?> loadDeviceId() async => deviceId;

  @override
  Future<void> saveDeviceId(String value) async {
    deviceId = value;
  }
}

class SecurePcHubIdentityMirror implements PcHubIdentityMirror {
  SecurePcHubIdentityMirror({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const String key = 'pc_hub_local_device_id_v1';
  final FlutterSecureStorage _storage;

  @override
  Future<String?> loadDeviceId() async {
    try {
      final String? value = await _storage.read(key: key);
      if (value == null || !isValidDeviceUuid(value)) return null;
      return value;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveDeviceId(String deviceId) async {
    try {
      await _storage.write(key: key, value: deviceId);
    } catch (_) {
      // 镜像失败不影响主注册表；下次启动仍可从 JSON 读取。
    }
  }
}