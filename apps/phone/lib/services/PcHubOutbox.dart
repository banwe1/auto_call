import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 待推送队列：只存 UID，推送时重新读本地最新记录，避免队列里的副本过期。
///
/// 用途：
/// - 同步失败（离线、反代未就绪）时记下没推出去的 UID；
/// - 下次自动同步成功后再清空，设置页据此显示「待同步 N 条」。
class PcHubOutbox {
  PcHubOutbox({Future<SharedPreferences> Function()? preferences})
      : _preferences = preferences ?? SharedPreferences.getInstance;

  static const String storageKey = 'pc_hub_outbox_v1';

  final Future<SharedPreferences> Function() _preferences;

  final Set<String> _uids = <String>{};

  /// 待推送条数，供 UI 监听。
  final ValueNotifier<int> pendingCount = ValueNotifier<int>(0);

  /// 当前待推送 UID（只读快照）。
  Set<String> get uids => Set<String>.unmodifiable(_uids);

  /// 从本地存储恢复队列。
  Future<void> load() async {
    final SharedPreferences prefs = await _preferences();
    final String? raw = prefs.getString(storageKey);
    _uids.clear();
    if (raw != null && raw.isNotEmpty) {
      try {
        final dynamic decoded = jsonDecode(raw);
        if (decoded is Map && decoded['uids'] is List) {
          for (final dynamic item in decoded['uids'] as List) {
            final String uid = '$item'.trim();
            if (uid.isNotEmpty) _uids.add(uid);
          }
        }
      } catch (_) {
        // 存储损坏时按空队列继续，下一次写入会覆盖。
      }
    }
    pendingCount.value = _uids.length;
  }

  /// 追加待推送 UID（去重）。
  Future<void> add(Iterable<String> uids) async {
    bool changed = false;
    for (final String uid in uids) {
      final String trimmed = uid.trim();
      if (trimmed.isEmpty) continue;
      if (_uids.add(trimmed)) changed = true;
    }
    if (!changed) return;
    await _persist();
  }

  /// 推送成功后移除。
  Future<void> removeAll(Iterable<String> uids) async {
    bool changed = false;
    for (final String uid in uids) {
      if (_uids.remove(uid.trim())) changed = true;
    }
    if (!changed) return;
    await _persist();
  }

  /// 清空队列（解除配对时调用）。
  Future<void> clear() async {
    if (_uids.isEmpty) {
      pendingCount.value = 0;
      return;
    }
    _uids.clear();
    await _persist();
  }

  Future<void> _persist() async {
    final SharedPreferences prefs = await _preferences();
    if (_uids.isEmpty) {
      await prefs.remove(storageKey);
    } else {
      await prefs.setString(
        storageKey,
        jsonEncode(<String, dynamic>{
          'uids': _uids.toList(growable: false),
        }),
      );
    }
    pendingCount.value = _uids.length;
  }
}
