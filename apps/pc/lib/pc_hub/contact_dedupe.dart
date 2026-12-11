import 'dart:convert';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/tsv_paste.dart';

/// 一组电话重复的联系人。
class DedupeGroup {
  const DedupeGroup({required this.primary, required this.duplicates});

  /// 保留下来的一条（更新时间最新，其次版本最高）。
  final CustomerContact primary;

  /// 将被标记删除并合并进 [primary] 的记录。
  final List<CustomerContact> duplicates;
}

/// 按电话查重与合并（纯逻辑，不碰存储与 UI）。
///
/// 电话按数字归一化（与粘贴导入共用 [TsvPaste.phoneKey]），
/// 已软删除的记录不参与查重。
class ContactDedupe {
  ContactDedupe._();

  /// 扫描重复电话；每组只把"最值得保留"的一条作为 primary。
  static List<DedupeGroup> scan(Iterable<CustomerContact> contacts) {
    final Map<String, List<CustomerContact>> buckets =
        <String, List<CustomerContact>>{};
    for (final CustomerContact contact in contacts) {
      if (contact.deletedAt != null) continue;
      final String key = TsvPaste.phoneKey(contact.phone);
      if (key.isEmpty) continue;
      buckets.putIfAbsent(key, () => <CustomerContact>[]).add(contact);
    }

    final List<DedupeGroup> groups = <DedupeGroup>[];
    for (final List<CustomerContact> bucket in buckets.values) {
      if (bucket.length < 2) continue;
      final List<CustomerContact> sorted = bucket.toList()
        ..sort(_compareForPrimary);
      groups.add(
        DedupeGroup(primary: sorted.first, duplicates: sorted.sublist(1)),
      );
    }
    groups.sort(
      (DedupeGroup a, DedupeGroup b) =>
          TsvPaste.phoneKey(a.primary.phone)
              .compareTo(TsvPaste.phoneKey(b.primary.phone)),
    );
    return groups;
  }

  /// 合并一组重复记录。
  ///
  /// 保留 primary 的 UID / 创建时间 / 评分；姓名、电话2、标签、备注、联系时间、
  /// 间隔天与 `records` 列表从其余记录补全，版本取组内最大值 +1。
  static CustomerContact merge(DedupeGroup group, {DateTime? now}) {
    final DateTime at = now ?? DateTime.now();
    final CustomerContact primary = group.primary;
    final List<CustomerContact> all = <CustomerContact>[
      primary,
      ...group.duplicates,
    ];
    final String primaryPhone = TsvPaste.phoneKey(primary.phone);

    String name = primary.name.trim();
    if (name.isEmpty || TsvPaste.phoneKey(name) == primaryPhone) {
      for (final CustomerContact other in all) {
        final String candidate = other.name.trim();
        if (candidate.isNotEmpty &&
            TsvPaste.phoneKey(candidate) != primaryPhone) {
          name = candidate;
          break;
        }
      }
    }

    String? phone2 = primary.phone2?.trim();
    if (phone2 == null || phone2.isEmpty) {
      for (final CustomerContact other in all) {
        final String candidate = (other.phone2 ?? '').trim();
        if (candidate.isNotEmpty) {
          phone2 = candidate;
          break;
        }
      }
    }

    String tag = primary.tag.trim();
    if (tag.isEmpty || tag == '客户') {
      for (final CustomerContact other in all) {
        final String candidate = other.tag.trim();
        if (candidate.isNotEmpty && candidate != '客户') {
          tag = candidate;
          break;
        }
      }
    }

    final Map<String, dynamic> note = Map<String, dynamic>.of(primary.note);
    String type = '${note['type'] ?? ''}'.trim();
    String remark = '${note['remark'] ?? ''}'.trim();
    int interval = _asInt(note['intervalDays']);
    DateTime? contactAt = DateTime.tryParse(
      '${note['contactAt'] ?? ''}'.trim(),
    );
    for (final CustomerContact other in all.skip(1)) {
      if (type.isEmpty) type = '${other.note['type'] ?? ''}'.trim();
      if (remark.isEmpty) remark = '${other.note['remark'] ?? ''}'.trim();
      final int otherInterval = _asInt(other.note['intervalDays']);
      if (otherInterval > interval) interval = otherInterval;
      final DateTime? otherAt = DateTime.tryParse(
        '${other.note['contactAt'] ?? ''}'.trim(),
      );
      if (otherAt != null &&
          (contactAt == null || otherAt.isAfter(contactAt))) {
        contactAt = otherAt;
      }
    }

    note['uid'] = primary.uid;
    note['type'] = type.isEmpty ? 'A' : type.toUpperCase();
    note['remark'] = remark;
    note['intervalDays'] = interval;
    if (contactAt == null) {
      note.remove('contactAt');
    } else {
      note['contactAt'] = contactAt.toIso8601String();
    }

    final List<dynamic> records = _unionLists(
      all.map((CustomerContact contact) => contact.note['records']),
    );
    final List<dynamic> records2 = _unionLists(
      all.map((CustomerContact contact) => contact.note['records2']),
    );
    if (records.isEmpty) {
      note.remove('records');
    } else {
      note['records'] = records;
    }
    if (records2.isEmpty) {
      note.remove('records2');
    } else {
      note['records2'] = records2;
    }

    // 电话3 与电话3记录是 PC 仅有的字段（手机端不使用），合并时保留并去重。
    final List<dynamic> records3 = _unionLists(
      all.map((CustomerContact contact) => contact.note['records3']),
    );
    if (records3.isEmpty) {
      note.remove('records3');
    } else {
      note['records3'] = records3;
    }

    String phone3 = '${note['phone3'] ?? ''}'.trim();
    if (phone3.isEmpty) {
      for (final CustomerContact other in all) {
        final String candidate = '${other.note['phone3'] ?? ''}'.trim();
        if (candidate.isNotEmpty) {
          phone3 = candidate;
          break;
        }
      }
    }
    if (phone3.isEmpty) {
      note.remove('phone3');
    } else {
      note['phone3'] = phone3;
    }

    int maxVersion = primary.version;
    for (final CustomerContact other in all.skip(1)) {
      if (other.version > maxVersion) maxVersion = other.version;
    }

    return CustomerContact(
      uid: primary.uid,
      name: name.isEmpty ? primary.phone : name,
      phone: primary.phone,
      phone2: phone2,
      tag: tag.isEmpty ? '客户' : tag,
      rating: primary.rating,
      createdAt: primary.createdAt,
      note: note,
      version: maxVersion + 1,
      updatedAt: at,
    );
  }

  /// 找到与 [phone] 同号（按数字归一化）的未删除记录。
  ///
  /// 用于回收站恢复前的同号提示：恢复一条已被查重合并掉的记录时，
  /// 主记录往往还在用同一个号码。
  static CustomerContact? findActiveByPhone(
    Iterable<CustomerContact> contacts,
    String phone,
  ) {
    final String key = TsvPaste.phoneKey(phone);
    if (key.isEmpty) return null;
    for (final CustomerContact contact in contacts) {
      if (contact.deletedAt != null) continue;
      if (TsvPaste.phoneKey(contact.phone) == key) return contact;
    }
    return null;
  }

  /// 被合并掉的记录：软删除（版本 +1、写 deletedAt），保证同步能传播删除。
  static List<CustomerContact> tombstones(DedupeGroup group, {DateTime? now}) {
    final DateTime at = now ?? DateTime.now();
    return group.duplicates
        .map(
          (CustomerContact contact) => contact.copyWith(
            version: contact.version + 1,
            updatedAt: at,
            deletedAt: at,
          ),
        )
        .toList(growable: false);
  }

  /// 主记录优先级：更新时间 → 版本 → 有效字段数量。
  static int _compareForPrimary(CustomerContact a, CustomerContact b) {
    final int byUpdated = b.updatedAt.compareTo(a.updatedAt);
    if (byUpdated != 0) return byUpdated;
    final int byVersion = b.version.compareTo(a.version);
    if (byVersion != 0) return byVersion;
    return _filledFieldCount(b).compareTo(_filledFieldCount(a));
  }

  static int _filledFieldCount(CustomerContact contact) {
    final String phone = TsvPaste.phoneKey(contact.phone);
    int score = 0;
    final String name = contact.name.trim();
    if (name.isNotEmpty && TsvPaste.phoneKey(name) != phone) score += 1;
    if ((contact.phone2 ?? '').trim().isNotEmpty) score += 1;
    final String tag = contact.tag.trim();
    if (tag.isNotEmpty && tag != '客户') score += 1;
    if ('${contact.note['remark'] ?? ''}'.trim().isNotEmpty) score += 1;
    if ('${contact.note['contactAt'] ?? ''}'.trim().isNotEmpty) score += 1;
    if (_asInt(contact.note['intervalDays']) > 0) score += 1;
    return score;
  }

  /// 合并多个列表字段，按内容去重并保持首次出现顺序。
  static List<dynamic> _unionLists(Iterable<Object?> values) {
    final List<dynamic> result = <dynamic>[];
    final Set<String> seen = <String>{};
    for (final Object? value in values) {
      if (value is! List) continue;
      for (final Object? item in value) {
        final String key = item is Map || item is List
            ? jsonEncode(item)
            : '$item';
        if (!seen.add(key)) continue;
        result.add(item);
      }
    }
    return result;
  }

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse('$value') ?? 0;
  }
}
