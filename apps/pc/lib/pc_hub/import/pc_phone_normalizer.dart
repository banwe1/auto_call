import 'pc_text_utils.dart';

/// 号码清洗（与手机端 `ImportService.normalizePhone` 同规则）。
///
/// 全角转半角 → 仅保留数字与 `+` → 去 `+` / `0086` / `86`(13 位) 前缀 →
/// 长度 6–15 → 手机号 `1[3-9]\d{9}`；开启固话时额外允许 `0\d{9,11}` 或 `\d{7,8}`。
class PcPhoneNormalizer {
  PcPhoneNormalizer._();

  static final RegExp _mobile = RegExp(r'^1[3-9]\d{9}$');
  static final RegExp _landline = RegExp(r'^(0\d{9,11}|\d{7,8})$');

  /// 清洗号码；非法/为空返回 null。
  static String? normalize(String raw, {bool allowLandline = false}) {
    String s = PcTextUtils.toHalfWidth(raw);
    if (s.isEmpty) return null;

    s = s.replaceAll(RegExp(r'[^\d+]'), '');
    if (s.isEmpty) return null;
    if (s.startsWith('+')) s = s.substring(1);
    if (s.startsWith('0086')) {
      s = s.substring(4);
    } else if (s.startsWith('86') && s.length == 13) {
      s = s.substring(2);
    }
    if (s.length < 6 || s.length > 15) return null;

    if (_mobile.hasMatch(s)) return s;
    if (allowLandline && _landline.hasMatch(s)) return s;
    return null;
  }
}
