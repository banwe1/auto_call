import 'dart:async';
import 'dart:io';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:flutter/foundation.dart';

/// PC Hub 的本机身份。
///
/// deviceId 只来自持久化文件或首次生成的 UUID；禁止用 MAC / 硬件指纹。
class PcHubLocalIdentity {
  const PcHubLocalIdentity({required this.deviceId, required this.name});

  final String deviceId;
  final String name;

  PcHubLocalIdentity copyWith({String? deviceId, String? name}) =>
      PcHubLocalIdentity(
        deviceId: deviceId ?? this.deviceId,
        name: name ?? this.name,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'deviceId': deviceId,
    'name': name,
  };
}

/// 单台手机在 PC 端的持久化记录。
class PcDeviceRecord {
  const PcDeviceRecord({
    required this.deviceId,
    required this.alias,
    this.lastIp,
    this.lastConnectedAt,
    this.isTrusted = false,
    this.isBlacklisted = false,
    this.lastReportedName,
    this.nameIsCustom = false,
  });

  final String deviceId;
  final String alias;
  final String? lastIp;
  final DateTime? lastConnectedAt;
  final bool isTrusted;
  final bool isBlacklisted;

  /// 手机 hello 最近一次上报的名称，用于在用户未手动改名前同步。
  final String? lastReportedName;
  final bool nameIsCustom;

  String get displayAlias {
    if (alias.trim().isNotEmpty) return alias.trim();
    if ((lastReportedName ?? '').trim().isNotEmpty) {
      return lastReportedName!.trim();
    }
    return deviceId.length >= 8 ? deviceId.substring(0, 8) : deviceId;
  }

  PcDeviceRecord copyWith({
    String? alias,
    String? lastIp,
    DateTime? lastConnectedAt,
    bool? isTrusted,
    bool? isBlacklisted,
    String? lastReportedName,
    bool? nameIsCustom,
  }) => PcDeviceRecord(
    deviceId: deviceId,
    alias: alias ?? this.alias,
    lastIp: lastIp ?? this.lastIp,
    lastConnectedAt: lastConnectedAt ?? this.lastConnectedAt,
    isTrusted: isTrusted ?? this.isTrusted,
    isBlacklisted: isBlacklisted ?? this.isBlacklisted,
    lastReportedName: lastReportedName ?? this.lastReportedName,
    nameIsCustom: nameIsCustom ?? this.nameIsCustom,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'deviceId': deviceId,
    'alias': alias,
    'lastIp': lastIp,
    'lastConnectedAt': lastConnectedAt?.toUtc().toIso8601String(),
    'isTrusted': isTrusted,
    'isBlacklisted': isBlacklisted,
    'meta': <String, dynamic>{
      'lastReportedName': lastReportedName,
      'nameIsCustom': nameIsCustom,
    },
  };

  static PcDeviceRecord? tryFromJson(Map<String, dynamic> json) {
    final String deviceId = '${json['deviceId'] ?? ''}'.trim();
    if (!isValidDeviceUuid(deviceId)) return null;
    final Object? rawMeta = json['meta'];
    final Map<String, dynamic> meta = rawMeta is Map
        ? rawMeta.map(
            (dynamic key, dynamic value) =>
                MapEntry<String, dynamic>(key.toString(), value),
          )
        : <String, dynamic>{};
    return PcDeviceRecord(
      deviceId: deviceId,
      alias: '${json['alias'] ?? ''}'.trim(),
      lastIp: (json['lastIp'] as String?)?.trim(),
      lastConnectedAt: DateTime.tryParse('${json['lastConnectedAt'] ?? ''}'),
      isTrusted: json['isTrusted'] == true,
      isBlacklisted: json['isBlacklisted'] == true,
      lastReportedName: (meta['lastReportedName'] as String?)?.trim(),
      nameIsCustom: meta['nameIsCustom'] == true,
    );
  }
}

/// 注册表落盘快照。
class PcHubDeviceRegistrySnapshot {
  const PcHubDeviceRegistrySnapshot({
    required this.localIdentity,
    required this.records,
    this.version = 1,
  });

  final int version;
  final PcHubLocalIdentity localIdentity;
  final List<PcDeviceRecord> records;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'version': version,
    'localDeviceId': localIdentity.deviceId,
    'localName': localIdentity.name,
    'devices': records.map((PcDeviceRecord item) => item.toJson()).toList(),
  };

  static PcHubDeviceRegistrySnapshot? tryFromJson(Map<String, dynamic> json) {
    final String deviceId = '${json['localDeviceId'] ?? ''}'.trim();
    if (!isValidDeviceUuid(deviceId)) return null;
    final String name = '${json['localName'] ?? ''}'.trim();
    final Object? rawDevices = json['devices'];
    final List<PcDeviceRecord> records = <PcDeviceRecord>[];
    if (rawDevices is List) {
      for (final Object? item in rawDevices) {
        if (item is! Map) continue;
        final PcDeviceRecord? record = PcDeviceRecord.tryFromJson(
          item.map(
            (dynamic key, dynamic value) =>
                MapEntry<String, dynamic>(key.toString(), value),
          ),
        );
        if (record != null) records.add(record);
      }
    }
    return PcHubDeviceRegistrySnapshot(
      version: json['version'] is int ? json['version'] as int : 1,
      localIdentity: PcHubLocalIdentity(
        deviceId: deviceId,
        name: name.isEmpty ? _defaultLocalName() : name,
      ),
      records: records,
    );
  }
}

String _defaultLocalName() {
  try {
    final String host = Platform.localHostname.trim();
    if (host.isNotEmpty) return host;
  } catch (_) {
    // 某些平台不支持 localHostname，回退固定名称。
  }
  return '我的电脑';
}

/// 注册表存储接口（便于测试替换）。
abstract class PcHubDeviceRegistryStorage {
  Future<PcHubDeviceRegistrySnapshot?> load();
  Future<void> save(PcHubDeviceRegistrySnapshot snapshot);
}

/// 本机 UUID 的 secure storage 镜像；JSON 损坏时仍能保持身份稳定。
abstract class PcHubIdentityMirror {
  Future<String?> loadDeviceId();
  Future<void> saveDeviceId(String deviceId);
}

/// PC 端设备注册表：本机身份 + 历史设备 + 信任/黑名单。
///
/// 这里不保存设备 token；token 由 `PcHubDeviceTokenStore` 独立管理。
class PcHubDeviceRegistry {
  PcHubDeviceRegistry({
    required this.storage,
    this.identityMirror,
    this.initialIdentity,
    this.saveDebounce = const Duration(milliseconds: 300),
  });

  final PcHubDeviceRegistryStorage storage;
  final PcHubIdentityMirror? identityMirror;
  final PcHubLocalIdentity? initialIdentity;
  final Duration saveDebounce;

  final Map<String, PcDeviceRecord> _records = <String, PcDeviceRecord>{};
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  PcHubLocalIdentity? _localIdentity;
  Timer? _saveTimer;
  bool _loaded = false;
  String? _persistenceError;

  PcHubLocalIdentity get localIdentity =>
      _localIdentity ??
      (_localIdentity =
          initialIdentity ??
          PcHubLocalIdentity(
            deviceId: generateDeviceUuidV4(),
            name: _defaultLocalName(),
          ));

  List<PcDeviceRecord> get records {
    final List<PcDeviceRecord> result = _records.values.toList();
    result.sort((PcDeviceRecord a, PcDeviceRecord b) {
      final DateTime aTime =
          a.lastConnectedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final DateTime bTime =
          b.lastConnectedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bTime.compareTo(aTime);
    });
    return List<PcDeviceRecord>.unmodifiable(result);
  }

  String? get persistenceError => _persistenceError;

  Future<void> load() async {
    if (_loaded) return;
    PcHubDeviceRegistrySnapshot? snapshot;
    try {
      snapshot = await storage.load();
    } catch (error) {
      _persistenceError = '$error';
    }

    final String? mirrorId = await identityMirror?.loadDeviceId();
    PcHubLocalIdentity? identity = snapshot?.localIdentity ?? initialIdentity;
    if (identity == null || !isValidDeviceUuid(identity.deviceId)) {
      identity = PcHubLocalIdentity(
        deviceId: isValidDeviceUuid(mirrorId ?? '')
            ? mirrorId!
            : generateDeviceUuidV4(),
        name: _defaultLocalName(),
      );
    }
    _localIdentity = identity;

    if (snapshot != null) {
      for (final PcDeviceRecord record in snapshot.records) {
        _records[record.deviceId] = record;
      }
    }
    _loaded = true;
    await identityMirror?.saveDeviceId(identity.deviceId);
    if (snapshot == null ||
        snapshot.localIdentity.deviceId != identity.deviceId) {
      await saveNow();
    }
    _bump();
  }

  PcDeviceRecord? byDeviceId(String deviceId) => _records[deviceId];

  bool isTrusted(String deviceId) {
    final PcDeviceRecord? record = _records[deviceId];
    return record != null && record.isTrusted && !record.isBlacklisted;
  }

  bool isBlacklisted(String deviceId) =>
      _records[deviceId]?.isBlacklisted ?? false;

  Future<void> setLocalName(String name) async {
    final String cleaned = sanitizeAlias(name, fallback: _defaultLocalName());
    if (cleaned == localIdentity.name) return;
    _localIdentity = localIdentity.copyWith(name: cleaned);
    _bump();
    await saveNow();
  }

  Future<void> touchConnected(
    PcDeviceRecord record, {
    required String ip,
    required String reportedName,
  }) async {
    final String safeReported = sanitizeAlias(
      reportedName,
      fallback: record.displayAlias,
    );
    final bool shouldUpdateAlias =
        !record.nameIsCustom && record.alias.trim() != safeReported;
    final PcDeviceRecord next = record.copyWith(
      alias: shouldUpdateAlias ? safeReported : record.alias,
      lastIp: ip,
      lastConnectedAt: DateTime.now().toUtc(),
      lastReportedName: safeReported,
    );
    if (_sameRecord(record, next)) return;
    _records[next.deviceId] = next;
    _bump();
    _scheduleSave();
  }

  Future<void> approve(
    String deviceId, {
    required String alias,
    required String ip,
  }) async {
    final PcDeviceRecord? existing = _records[deviceId];
    final String safeAlias = sanitizeAlias(
      alias,
      fallback: existing?.displayAlias ?? '手机',
    );
    final PcDeviceRecord next =
        (existing ?? PcDeviceRecord(deviceId: deviceId, alias: safeAlias))
            .copyWith(
              alias: existing?.nameIsCustom == true
                  ? existing!.alias
                  : safeAlias,
              lastIp: ip,
              lastConnectedAt: DateTime.now().toUtc(),
              isTrusted: true,
              isBlacklisted: false,
              lastReportedName: safeAlias,
            );
    _records[deviceId] = next;
    _bump();
    await saveNow();
  }

  Future<void> rename(String deviceId, String alias) async {
    final PcDeviceRecord? record = _records[deviceId];
    if (record == null) return;
    final String safeAlias = sanitizeAlias(
      alias,
      fallback: record.displayAlias,
    );
    _records[deviceId] = record.copyWith(
      alias: safeAlias,
      isTrusted: true,
      nameIsCustom: true,
    );
    _bump();
    await saveNow();
  }

  /// 返回 false 表示该记录是黑名单，必须先解除拉黑。
  Future<bool> removeRecord(String deviceId) async {
    final PcDeviceRecord? record = _records[deviceId];
    if (record == null) return true;
    if (record.isBlacklisted) return false;
    _records.remove(deviceId);
    _bump();
    await saveNow();
    return true;
  }

  Future<void> addToBlacklist(String deviceId) async {
    final PcDeviceRecord? record = _records[deviceId];
    if (record == null) return;
    _records[deviceId] = record.copyWith(isBlacklisted: true, isTrusted: false);
    _bump();
    await saveNow();
  }

  Future<void> unblock(String deviceId) async {
    final PcDeviceRecord? record = _records[deviceId];
    if (record == null || !record.isBlacklisted) return;
    _records[deviceId] = record.copyWith(isBlacklisted: false);
    _bump();
    await saveNow();
  }

  Future<void> saveNow() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    try {
      await storage.save(
        PcHubDeviceRegistrySnapshot(
          localIdentity: localIdentity,
          records: records,
        ),
      );
      _persistenceError = null;
    } catch (error) {
      _persistenceError = '$error';
    }
  }

  Future<void> flush() => saveNow();

  void dispose() {
    _saveTimer?.cancel();
    _saveTimer = null;
    revision.dispose();
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(saveDebounce, () => unawaited(saveNow()));
  }

  void _bump() => revision.value++;

  bool _sameRecord(PcDeviceRecord a, PcDeviceRecord b) =>
      a.alias == b.alias &&
      a.lastIp == b.lastIp &&
      a.lastConnectedAt == b.lastConnectedAt &&
      a.isTrusted == b.isTrusted &&
      a.isBlacklisted == b.isBlacklisted &&
      a.lastReportedName == b.lastReportedName &&
      a.nameIsCustom == b.nameIsCustom;
}

/// 清理设备名：去掉控制字符、压缩空白、限制长度。
String sanitizeAlias(String raw, {required String fallback}) {
  String value = raw
      .replaceAll(RegExp(r'[\u0000-\u001F\u007F]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (value.isEmpty) value = fallback;
  if (value.length > 40) value = value.substring(0, 40);
  return value;
}
