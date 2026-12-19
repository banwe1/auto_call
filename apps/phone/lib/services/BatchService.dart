import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 拨号批次（对应 base 的「集合」）
///
/// 同步元数据与客户实体一致：`id` 即 `recordId`；`updatedAt/version` 决定
/// 冲突胜负，删除写入 `deletedAt` 墓碑，列表默认只展示未删除批次。
class DialBatch {
  DialBatch({
    required this.id,
    required this.name,
    required this.createdAt,
    this.total = 0,
    this.dialed = 0,
    this.connected = 0,
    this.customer = 0,
    this.pinned = false,
    this.sourceDeviceId = '',
    DateTime? updatedAt,
    this.version = 1,
    this.deletedAt,
  }) : updatedAt = updatedAt ?? createdAt;

  final String id;
  String name;
  final DateTime createdAt;
  int total;
  int dialed;
  int connected;
  int customer;
  bool pinned;

  /// 首次创建该批次的设备 ID（PC 新建时为空）。
  String sourceDeviceId;

  /// 最后修改时间；任何一次编辑都会推进。
  DateTime updatedAt;

  /// 乐观并发版本。
  int version;

  /// 软删除墓碑；非空表示已删除。
  DateTime? deletedAt;

  bool get deleted => deletedAt != null;

  int get remaining {
    final int value = total - dialed;
    return value < 0 ? 0 : value;
  }

  /// 本地编辑后推进版本与时间，保证同步时判定为较新。
  void touch({String? deviceId}) {
    updatedAt = DateTime.now();
    version += 1;
    final String source = (deviceId ?? '').trim();
    if (source.isNotEmpty && sourceDeviceId.isEmpty) sourceDeviceId = source;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'createdAt': createdAt.toIso8601String(),
        'total': total,
        'dialed': dialed,
        'connected': connected,
        'customer': customer,
        'pinned': pinned,
        'sourceDeviceId': sourceDeviceId,
        'updatedAt': updatedAt.toIso8601String(),
        'version': version,
        if (deletedAt != null) 'deletedAt': deletedAt!.toIso8601String(),
      };

  factory DialBatch.fromJson(Map<String, dynamic> json) {
    return DialBatch(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      createdAt: DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
          DateTime.now(),
      total: (json['total'] as num?)?.toInt() ?? 0,
      dialed: (json['dialed'] as num?)?.toInt() ?? 0,
      connected: (json['connected'] as num?)?.toInt() ?? 0,
      customer: (json['customer'] as num?)?.toInt() ?? 0,
      pinned: (json['pinned'] as bool?) ?? false,
      sourceDeviceId: '${json['sourceDeviceId'] ?? ''}',
      updatedAt: DateTime.tryParse('${json['updatedAt'] ?? ''}'),
      version: (json['version'] as num?)?.toInt() ?? 1,
      deletedAt: DateTime.tryParse('${json['deletedAt'] ?? ''}'),
    );
  }
}

/// 批次持久化（SharedPreferences，跨平台，无需新增依赖）
class BatchService {
  static const String _key = 'dial_batches';

  List<DialBatch>? _cache;

  Future<List<DialBatch>> load() async {
    final List<DialBatch> all = await loadAll();
    return all.where((DialBatch e) => !e.deleted).toList(growable: false);
  }

  /// 读取全部批次（含已删除墓碑），供同步合并使用。
  Future<List<DialBatch>> loadAll() async {
    if (_cache != null) return _cache!;
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? raw = prefs.getString(_key);
    final List<DialBatch> batches = <DialBatch>[];
    if (raw != null && raw.isNotEmpty) {
      try {
        final List<dynamic> list = jsonDecode(raw) as List<dynamic>;
        for (final dynamic item in list) {
          if (item is Map<String, dynamic>) {
            batches.add(DialBatch.fromJson(item));
          } else if (item is Map) {
            batches.add(DialBatch.fromJson(
              item.map((dynamic k, dynamic v) =>
                  MapEntry<String, dynamic>(k.toString(), v)),
            ));
          }
        }
      } catch (_) {
        // 数据损坏时忽略，保持空列表
      }
    }
    _sortInPlace(batches);
    _cache = batches;
    return batches;
  }

  void _sortInPlace(List<DialBatch> batches) {
    batches.sort((DialBatch a, DialBatch b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      return b.createdAt.compareTo(a.createdAt);
    });
  }

  Future<void> _persist(List<DialBatch> batches) async {
    _cache = batches;
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode(batches.map((DialBatch e) => e.toJson()).toList()),
    );
  }

  Future<DialBatch> create({
    required String name,
    required int total,
    String sourceDeviceId = '',
  }) async {
    final List<DialBatch> batches = List<DialBatch>.from(await loadAll());
    final DateTime now = DateTime.now();
    final DialBatch batch = DialBatch(
      id: 'b_${now.millisecondsSinceEpoch}',
      name: name,
      createdAt: now,
      updatedAt: now,
      total: total,
      sourceDeviceId: sourceDeviceId,
    );
    batches.insert(0, batch);
    await _persist(batches);
    return batch;
  }

  /// 软删除：写墓碑并推进版本，同步到 PC 后列表隐藏而非物理删除。
  Future<void> delete(String id) async {
    final List<DialBatch> batches = List<DialBatch>.from(await loadAll());
    for (final DialBatch e in batches) {
      if (e.id == id) {
        e.deletedAt = DateTime.now();
        e.touch();
      }
    }
    await _persist(batches);
  }

  Future<void> rename(String id, String name) async {
    final List<DialBatch> batches = List<DialBatch>.from(await loadAll());
    for (final DialBatch e in batches) {
      if (e.id == id) {
        e.name = name;
        e.touch();
      }
    }
    await _persist(batches);
  }

  Future<void> togglePin(String id) async {
    final List<DialBatch> batches = List<DialBatch>.from(await loadAll());
    for (final DialBatch e in batches) {
      if (e.id == id) {
        e.pinned = !e.pinned;
        e.touch();
      }
    }
    await _persist(batches);
  }

  /// 更新某个批次的统计（引擎每拨一通调用一次）
  Future<void> updateCounters(
    String id, {
    int dialedDelta = 0,
    int connectedDelta = 0,
    int customerDelta = 0,
  }) async {
    final List<DialBatch> batches = List<DialBatch>.from(await loadAll());
    for (final DialBatch e in batches) {
      if (e.id == id) {
        e.dialed += dialedDelta;
        e.connected += connectedDelta;
        e.customer += customerDelta;
        e.touch();
      }
    }
    await _persist(batches);
  }

  Future<void> setTotal(String id, int total) async {
    final List<DialBatch> batches = List<DialBatch>.from(await loadAll());
    for (final DialBatch e in batches) {
      if (e.id == id) {
        e.total = total;
        e.touch();
      }
    }
    await _persist(batches);
  }

  /// 清空全部批次（含墓碑），用于数据管理与远程擦除。
  Future<void> clearAll() async {
    _cache = <DialBatch>[];
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }

  /// 合并远端批次：按 id 幂等 upsert，远端的 updatedAt/version 更新才覆盖本地。
  Future<void> mergeRemote(Iterable<DialBatch> incoming) async {
    final List<DialBatch> batches = List<DialBatch>.from(await loadAll());
    final Map<String, int> index = <String, int>{
      for (int i = 0; i < batches.length; i++) batches[i].id: i,
    };
    bool changed = false;
    for (final DialBatch remote in incoming) {
      final int? at = index[remote.id];
      if (at == null) {
        index[remote.id] = batches.length;
        batches.add(remote);
        changed = true;
      } else if (_remoteNewer(remote, batches[at])) {
        batches[at] = remote;
        changed = true;
      }
    }
    if (changed) await _persist(batches);
  }

  static bool _remoteNewer(DialBatch remote, DialBatch local) {
    final int cmp = remote.updatedAt.compareTo(local.updatedAt);
    if (cmp != 0) return cmp > 0;
    return remote.version > local.version;
  }
}
