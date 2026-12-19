import 'dart:convert';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'CallLogSyncService.dart';

/// 手机侧通话记录缓存（应用层持久化）。
///
/// 原生拨号历史只读且只保留最近若干条，无法写回；从 PC 拉回的通话（例如
/// 另一设备上报或电脑补录）以及合并后的完整视图都存这里，避免"拉下来就丢"。
class CallLogCacheStore {
  CallLogCacheStore({Future<SharedPreferences> Function()? preferences})
      : _preferences = preferences ?? SharedPreferences.getInstance;

  static const String storageKey = 'pc_hub_call_log_cache_v1';

  final Future<SharedPreferences> Function() _preferences;

  /// 读取缓存的通话记录；存储损坏时按空集合继续。
  Future<List<CallLog>> loadAll() async {
    final SharedPreferences prefs = await _preferences();
    final String? raw = prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) return <CallLog>[];
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is! List) return <CallLog>[];
      final List<CallLog> result = <CallLog>[];
      for (final dynamic item in decoded) {
        if (item is! Map) continue;
        final CallLog call = CallLog.fromJson(
          item.map(
            (dynamic key, dynamic value) =>
                MapEntry<String, dynamic>(key.toString(), value),
          ),
        );
        if (call.recordId.isNotEmpty) result.add(call);
      }
      return result;
    } catch (_) {
      return <CallLog>[];
    }
  }

  /// 覆盖式保存全部通话记录。
  Future<void> saveAll(Iterable<CallLog> calls) async {
    final SharedPreferences prefs = await _preferences();
    final List<Map<String, dynamic>> data =
        calls.map((CallLog call) => call.toJson()).toList(growable: false);
    if (data.isEmpty) {
      await prefs.remove(storageKey);
      return;
    }
    await prefs.setString(storageKey, jsonEncode(data));
  }

  /// 把新增记录并入缓存（事件合并，事实不覆盖）。
  Future<List<CallLog>> merge(Iterable<CallLog> incoming) async {
    final List<CallLog> merged = CallLogSyncService.mergeEvents(
      await loadAll(),
      incoming,
    );
    await saveAll(merged);
    return merged;
  }

  /// 清空应用层通话记录缓存（系统通话记录只读，不在清理范围）。
  Future<void> clear() async {
    final SharedPreferences prefs = await _preferences();
    await prefs.remove(storageKey);
  }
}
