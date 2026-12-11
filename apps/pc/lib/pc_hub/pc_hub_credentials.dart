import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// PC Hub 的长期凭据。
///
/// 持久化的意义：配对码与通行证 token 不再每次启动随机变化，
/// 手机配对一次即可长期复用，PC 重启后也不会被踢下线。
class PcHubCredentials {
  const PcHubCredentials({required this.token, required this.pairingCode});

  /// 配对手机会话用的通行证（HTTP `Authorization: Bearer` 与 WebSocket token）。
  final String token;

  /// 电脑端界面展示的短配对码。
  final String pairingCode;

  /// 生成全新凭据：token 16 字节（32 hex）、配对码 4 字节（8 hex）。
  static PcHubCredentials generate() =>
      PcHubCredentials(token: _randomHex(16), pairingCode: _randomHex(4));

  static String _randomHex(int bytes) {
    final Random random = Random.secure();
    final StringBuffer buffer = StringBuffer();
    for (int i = 0; i < bytes; i++) {
      buffer.write(random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }
}

/// 凭据存储接口（便于测试替换）。
abstract class PcHubCredentialStore {
  /// 读取已保存凭据；不存在返回 null。
  Future<PcHubCredentials?> load();

  /// 写入凭据（覆盖旧值）。
  Future<void> save(PcHubCredentials credentials);
}

/// 基于 flutter_secure_storage 的实现。
///
/// Windows 使用 DPAPI 加密后落盘，不存明文；读取失败按「没有凭据」处理。
class SecurePcHubCredentialStore implements PcHubCredentialStore {
  SecurePcHubCredentialStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const String tokenKey = 'pc_hub_token_v1';
  static const String pairingCodeKey = 'pc_hub_pairing_code_v1';

  final FlutterSecureStorage _storage;

  @override
  Future<PcHubCredentials?> load() async {
    final String? token = await _storage.read(key: tokenKey);
    final String? code = await _storage.read(key: pairingCodeKey);
    if (token == null || token.isEmpty || code == null || code.isEmpty) {
      return null;
    }
    return PcHubCredentials(token: token, pairingCode: code);
  }

  @override
  Future<void> save(PcHubCredentials credentials) async {
    await _storage.write(key: tokenKey, value: credentials.token);
    await _storage.write(key: pairingCodeKey, value: credentials.pairingCode);
  }
}

/// 读取已有凭据；没有则生成并保存。
///
/// 存储不可用（平台不支持、首次运行权限问题等）时不阻塞启动：
/// 返回本次运行有效的内存凭据，只是下次启动会换新的。
Future<PcHubCredentials> loadOrCreatePcHubCredentials(
  PcHubCredentialStore store, {
  PcHubCredentials Function()? generator,
}) async {
  final PcHubCredentials Function() create =
      generator ?? PcHubCredentials.generate;
  try {
    final PcHubCredentials? existing = await store.load();
    if (existing != null) return existing;
  } catch (_) {
    // 读取失败按「无凭据」处理，下面生成新值。
  }
  final PcHubCredentials created = create();
  try {
    await store.save(created);
  } catch (_) {
    // 保存失败不影响本次运行，凭据仅存内存。
  }
  return created;
}
