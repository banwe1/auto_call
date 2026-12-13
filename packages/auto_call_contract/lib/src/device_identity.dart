import 'dart:math';

/// 生成设备身份用的 UUID。
///
/// 设备身份只能来自这里或持久化文件，禁止读取 MAC / hardwareAddress 等
/// 硬件指纹。UUID 在设备生命周期内保持稳定，用于 PC 端按 deviceId 识别
/// 同一台手机，即使它的局域网 IP 发生变化。
String generateDeviceUuidV4([Random? random]) {
  final Random source = random ?? Random.secure();
  final List<int> bytes = List<int>.generate(16, (_) => source.nextInt(256));

  // RFC 4122：版本 4（0100）+ 变体 10xx。
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;

  final StringBuffer buffer = StringBuffer();
  for (int i = 0; i < bytes.length; i++) {
    if (i == 4 || i == 6 || i == 8 || i == 10) buffer.write('-');
    buffer.write(bytes[i].toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

/// 校验标准 UUID v4 字符串（大小写不敏感）。
///
/// 只接受带连字符的 8-4-4-4-12 形式，且版本位为 4、变体位为 8/9/a/b。
bool isValidDeviceUuid(String value) {
  final RegExp pattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-4[0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
  );
  return pattern.hasMatch(value);
}
