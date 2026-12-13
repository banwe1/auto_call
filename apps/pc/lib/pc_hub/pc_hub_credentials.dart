import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// PC Hub 的长期凭据。
///
/// v2 起不再有全局 token：每台手机配对后各自签发设备令牌。
/// 这里只保存界面展示和首次配对使用的 6 位数字配对码。
class PcHubCredentials {
  const PcHubCredentials({required this.pairingCode});

  /// 电脑端界面展示的 6 位数字配对码。
  final String pairingCode;

  /// 生成全新 6 位数字配对码（保留前导 0）。
  static PcHubCredentials generate([Random? random]) =>
      PcHubCredentials(pairingCode: generatePairingCode(random));

  /// 生成 `000000`–`999999` 的字符串。
  static String generatePairingCode([Random? random]) {
    final Random source = random ?? Random.secure();
    return source.nextInt(1000000).toString().padLeft(6, '0');
  }
}

/// 凭据存储接口（便于测试替换）。
abstract class PcHubCredentialStore {
  /// 读取已保存凭据；不存在或格式非法返回 null。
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

  static const String pairingCodeKey = 'pc_hub_pairing_code_v1';

  final FlutterSecureStorage _storage;

  @override
  Future<PcHubCredentials?> load() async {
    try {
      final String? code = await _storage.read(key: pairingCodeKey);
      if (code == null || !RegExp(r'^\d{6}$').hasMatch(code)) return null;
      return PcHubCredentials(pairingCode: code);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(PcHubCredentials credentials) async {
    await _storage.write(
      key: pairingCodeKey,
      value: credentials.pairingCode,
    );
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
