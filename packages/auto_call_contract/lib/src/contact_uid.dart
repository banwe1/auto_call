import 'dart:math';

/// 联系人 UID 生成器。
///
/// UID 是同步锚点：手机端和 PC Hub 都以 [uid] 识别同一个联系人。
class ContactUid {
  ContactUid._();

  static final Random _random = Random.secure();

  /// 生成 16 字节随机数的十六进制字符串。
  static String generate() {
    final StringBuffer buffer = StringBuffer();
    for (int i = 0; i < 16; i++) {
      buffer.write(_random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  /// 确保 UID 非空；空值时生成新 UID。
  static String ensure(String value) {
    final String trimmed = value.trim();
    return trimmed.isEmpty ? generate() : trimmed;
  }
}
