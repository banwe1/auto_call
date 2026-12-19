import 'package:shared_preferences/shared_preferences.dart';

import '../constants/AppConstants.dart';

/// 自定义标签库。
///
/// - 预设标签硬编码在 [AppConstants.PRESET_TAGS]，不可删除；
/// - 自定义标签存于 shared_preferences（键 custom_tag_library），可增可删；
/// - 编辑页与筛选页的候选标签统一来源：预设 + 本库。
class TagLibrary {
  TagLibrary._();

  static const String _key = 'custom_tag_library';

  static List<String>? _cache;

  /// 读取自定义标签（不含预设）
  static Future<List<String>> load() async {
    final List<String>? cached = _cache;
    if (cached != null) return List<String>.from(cached);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<String> values = prefs.getStringList(_key) ?? <String>[];
    _cache = values;
    return List<String>.from(values);
  }

  /// 全部可选标签 = 预设 + 自定义
  static Future<List<String>> loadAll() async {
    final List<String> custom = await load();
    return <String>[...AppConstants.PRESET_TAGS, ...custom];
  }

  /// 新增自定义标签；成功返回 null，失败返回提示文案
  static Future<String?> add(String tag) async {
    final String value = tag.trim();
    if (value.isEmpty) return AppConstants.HINT_INPUT_TAG;
    if (value.length > AppConstants.MAX_TAG_LENGTH) {
      return AppConstants.MSG_TAG_TOO_LONG;
    }
    final List<String> custom = await load();
    if (value == AppConstants.DEFAULT_LABEL ||
        AppConstants.PRESET_TAGS.contains(value) ||
        custom.contains(value)) {
      return AppConstants.MSG_TAG_EXISTS;
    }
    if (custom.length >= AppConstants.MAX_CUSTOM_TAGS) {
      return AppConstants.MSG_CUSTOM_TAG_LIMIT;
    }
    await _save(<String>[...custom, value]);
    return null;
  }

  /// 删除自定义标签（预设标签不允许删除）；返回是否删除成功
  static Future<bool> remove(String tag) async {
    if (AppConstants.PRESET_TAGS.contains(tag)) return false;
    final List<String> custom = await load();
    if (!custom.contains(tag)) return false;
    await _save(custom.where((String e) => e != tag).toList());
    return true;
  }

  static Future<void> _save(List<String> values) async {
    _cache = List<String>.from(values);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, values);
  }
}
