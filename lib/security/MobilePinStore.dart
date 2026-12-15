import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// PBKDF2-HMAC-SHA256（RFC 8018），用于把 6 位 PIN 派生为固定长度校验值。
Uint8List mobilePbkdf2Derive({
  required String pin,
  required List<int> salt,
  required int iterations,
  required int length,
}) {
  final Hmac hmac = Hmac(sha256, utf8.encode(pin));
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
bool mobileConstantTimeEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  int diff = 0;
  for (int i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

/// 手机端应用锁 PIN 的安全存储：仅存 salt / verifier / iterations / 失败次数。
/// 禁止保存明文 PIN；Android 由系统安全存储负责加密落盘。
class MobilePinStore {
  MobilePinStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const String saltKey = 'autocall_mobile_pin_salt_v1';
  static const String verifierKey = 'autocall_mobile_pin_verifier_v1';
  static const String iterationsKey = 'autocall_mobile_pin_iterations_v1';
  static const String failKey = 'autocall_mobile_pin_fail_v1';

  /// 手机端使用 15 万次迭代，兼顾纯 Dart 派生耗时与离线猜测成本。
  static const int defaultIterations = 150000;
  static const int saltLength = 16;
  static const int keyLength = 32;

  final FlutterSecureStorage _storage;

  /// 是否已设置过应用锁 PIN；读取失败一律按未设置处理。
  Future<bool> hasPin() async {
    try {
      final String? verifier = await _storage.read(key: verifierKey);
      return verifier != null && verifier.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// 设置 / 重置 PIN：生成随机 salt，派生存 verifier 后写入安全存储。
  Future<void> setPin(String pin) async {
    final Uint8List salt = _randomBytes(saltLength);
    final Uint8List verifier = mobilePbkdf2Derive(
      pin: pin,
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
      final Uint8List actual = mobilePbkdf2Derive(
        pin: pin,
        salt: salt,
        iterations: iterations,
        length: expected.length,
      );
      return mobileConstantTimeEquals(actual, expected);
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
      // 失败次数持久化失败不影响解锁流程。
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
