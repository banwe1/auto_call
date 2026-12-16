import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 数据库密钥存储：随机 32 字节密钥，仅存于系统安全存储（Windows 走 DPAPI）。
///
/// 设计（[增量 14] D1=K2 变体）：数据库本身用这里的**随机密钥**做 SQLCipher 加密；
/// PIN 只作为界面锁门控；改 PIN 不影响数据库密钥（无需 `PRAGMA rekey`）。
class PcDatabaseKeyStore {
  PcDatabaseKeyStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const String keyName = 'autocall_pc_dbkey_v1';
  static const int keyLength = 32;

  final FlutterSecureStorage _storage;

  /// 读取已有密钥；不存在则生成并持久化。返回 32 字节原始密钥。
  Future<Uint8List> getOrCreateKey() async {
    final String? existing = await _storage.read(key: keyName);
    if (existing != null && existing.isNotEmpty) {
      try {
        final Uint8List decoded = base64Decode(existing);
        if (decoded.length == keyLength) return decoded;
      } catch (_) {
        // 损坏则重建。
      }
    }
    final Uint8List created = _randomBytes(keyLength);
    await _storage.write(key: keyName, value: base64Encode(created));
    return created;
  }

  /// 是否已存在有效密钥（用于判断是否首次加密运行）。
  Future<bool> hasKey() async {
    final String? existing = await _storage.read(key: keyName);
    return existing != null && existing.isNotEmpty;
  }

  static Uint8List _randomBytes(int length) {
    final Random random = Random.secure();
    final Uint8List bytes = Uint8List(length);
    for (int i = 0; i < length; i++) {
      bytes[i] = random.nextInt(256);
    }
    return bytes;
  }
}
