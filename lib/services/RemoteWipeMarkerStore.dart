import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 远程擦除恢复标记：先写标记再擦除，进程中断后下次启动可继续。
class RemoteWipeMarkerStore {
  RemoteWipeMarkerStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const String storageKey = 'mobile_remote_wipe_pending_v1';

  final FlutterSecureStorage _storage;

  Future<String?> loadWipeId() async {
    try {
      final String? raw = await _storage.read(key: storageKey);
      if (raw == null || raw.isEmpty) return null;
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final String wipeId = '${decoded['wipeId'] ?? ''}'.trim();
      return wipeId.isEmpty ? null : wipeId;
    } catch (_) {
      return null;
    }
  }

  Future<void> markPending(String wipeId) async {
    await _storage.write(
      key: storageKey,
      value: jsonEncode(<String, dynamic>{
        'wipeId': wipeId,
        'requestedAt': DateTime.now().toUtc().toIso8601String(),
      }),
    );
  }

  Future<void> clear() async {
    await _storage.delete(key: storageKey);
  }
}
