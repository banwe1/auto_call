import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// PBKDF2-HMAC-SHA256（RFC 8018）。
///
/// 仅用于把用户 PIN 派生为固定长度校验值；不保存明文。桌面端一次 31 万次迭代
/// 约需数百毫秒到一秒，属可接受范围（登录/设置时各一次）。
Uint8List pbkdf2Derive({
  required String password,
  required List<int> salt,
  required int iterations,
  required int length,
}) {
  final Hmac hmac = Hmac(sha256, utf8.encode(password));
  const int hLen = 32;
  final int blocks = (length + hLen - 1) ~/ hLen;
  final List<int> output = <int>[];
  for (int block = 1; block <= blocks; block++) {
    final List<int> blockIndex = <int>[
      (block >> 24) & 0xff,
      (block >> 16) & 0xff,
      (block >> 8) & 0xff,
      block & 0xff,
    ];
    List<int> u = hmac.convert(<int>[...salt, ...blockIndex]).bytes;
    final List<int> t = List<int>.of(u);
    for (int i = 1; i < iterations; i++) {
      u = hmac.convert(u).bytes;
      for (int j = 0; j < t.length; j++) {
        t[j] ^= u[j];
      }
    }
    output.addAll(t);
  }
  return Uint8List.fromList(output.sublist(0, length));
}

/// 定长比较，避免按字节提前返回带来的时序差异。
bool constantTimeEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  int diff = 0;
  for (int i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

/// PC 端 PIN 的安全存储：仅存 salt / verifier / iterations / 失败次数，不存明文。
///
/// Windows 下 [FlutterSecureStorage] 走 DPAPI 加密落盘。
class PcPinStore {
  PcPinStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const String saltKey = 'autocall_pc_pin_salt_v1';
  static const String verifierKey = 'autocall_pc_pin_verifier_v1';
  static const String iterationsKey = 'autocall_pc_pin_iterations_v1';
  static const String failKey = 'autocall_pc_pin_fail_v1';

  static const int defaultIterations = 310000;
  static const int saltLength = 16;
  static const int keyLength = 32;

  final FlutterSecureStorage _storage;

  /// 是否已设置过 PIN。
  Future<bool> hasPin() async {
    try {
      final String? verifier = await _storage.read(key: verifierKey);
      return verifier != null && verifier.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// 设置/重置 PIN：生成随机 salt，派生存 verifier 并写盘。
  Future<void> setPin(String pin) async {
    final Uint8List salt = _randomBytes(saltLength);
    final Uint8List verifier = pbkdf2Derive(
      password: pin,
      salt: salt,
      iterations: defaultIterations,
      length: keyLength,
    );
    await _storage.write(key: saltKey, value: base64Encode(salt));
    await _storage.write(
      key: iterationsKey,
      value: defaultIterations.toString(),
    );
    await _storage.write(key: verifierKey, value: base64Encode(verifier));
    await saveFailCount(0);
  }

  /// 校验 PIN；未设置或存储异常一律返回 false。
  Future<bool> verify(String pin) async {
    try {
      final String? verifierB64 = await _storage.read(key: verifierKey);
      final String? saltB64 = await _storage.read(key: saltKey);
      if (verifierB64 == null || saltB64 == null) return false;
      final int iterations =
          int.tryParse(await _storage.read(key: iterationsKey) ?? '') ??
          defaultIterations;
      final Uint8List salt = base64Decode(saltB64);
      final Uint8List expected = base64Decode(verifierB64);
      final Uint8List actual = pbkdf2Derive(
        password: pin,
        salt: salt,
        iterations: iterations,
        length: expected.length,
      );
      return constantTimeEquals(actual, expected);
    } catch (_) {
      return false;
    }
  }

  Future<int> loadFailCount() async {
    try {
      return int.tryParse(await _storage.read(key: failKey) ?? '') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<void> saveFailCount(int count) async {
    try {
      await _storage.write(key: failKey, value: count.toString());
    } catch (_) {
      // 失败次数持久化失败不影响登录流程。
    }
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
