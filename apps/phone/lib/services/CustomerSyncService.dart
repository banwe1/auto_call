import 'dart:convert';

import 'package:auto_call_contract/auto_call_contract.dart';

import '../viewmodels/Customer.dart';
import 'NumberMeta.dart';

/// 一个可同步的联系人快照。
///
/// note 保留全部业务字段（跟进记录、类型、联络计划等），避免 PC/手机
/// 任何一方丢失未知字段。
class CustomerSyncRecord {
  const CustomerSyncRecord({
    required this.uid,
    required this.name,
    required this.phone,
    required this.tag,
    required this.rating,
    required this.createdAt,
    required this.note,
    required this.version,
    required this.updatedAt,
    this.deletedAt,
  });

  final String uid;
  final String name;
  final String phone;
  final String tag;
  final int rating;
  final DateTime createdAt;
  final Map<String, dynamic> note;
  final int version;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  bool get deleted => deletedAt != null;

  /// 转成共享契约对象，交给 [CustomerSyncEngine] 合并。
  CustomerContact toContact() {
    final dynamic rawPhone2 = note['backupPhone'];
    final String? phone2 = rawPhone2 is String && rawPhone2.trim().isNotEmpty
        ? rawPhone2.trim()
        : null;
    return CustomerContact(
      uid: uid,
      name: name,
      phone: phone,
      phone2: phone2,
      tag: tag,
      rating: rating,
      createdAt: createdAt,
      note: note,
      version: version,
      updatedAt: updatedAt,
      deletedAt: deletedAt,
    );
  }

  factory CustomerSyncRecord.fromContact(CustomerContact contact) {
    return CustomerSyncRecord(
      uid: contact.uid,
      name: contact.name,
      phone: contact.phone,
      tag: contact.tag,
      rating: contact.rating,
      createdAt: contact.createdAt,
      note: contact.note,
      version: contact.version,
      updatedAt: contact.updatedAt,
      deletedAt: contact.deletedAt,
    );
  }

  /// 构造同步记录。跟进记录（records/records2/records3）由 PC 统一维护：
  /// 手机端仅展示，推送/比对时一律剔除，避免手机整行同步覆盖 PC 的跟进。
  factory CustomerSyncRecord.fromCustomer(Customer customer) {
    final Map<String, dynamic> note =
        Map<String, dynamic>.from(NumberMeta.raw(customer))
          ..remove('records')
          ..remove('records2')
          ..remove('records3');
    return CustomerSyncRecord(
      uid: NumberMeta.ensureUid(customer),
      name: customer.name,
      phone: customer.phone,
      tag: customer.tag,
      rating: customer.rating,
      createdAt: customer.createdAt,
      note: note,
      version: NumberMeta.versionOf(customer),
      updatedAt: NumberMeta.updatedAtOf(customer) ?? customer.createdAt,
      deletedAt: NumberMeta.deletedAtOf(customer),
    );
  }

  factory CustomerSyncRecord.fromJson(Map<String, dynamic> json) {
    final dynamic rawNote = json['note'];
    final DateTime createdAt =
        DateTime.tryParse('${json['createdAt'] ?? ''}') ??
            DateTime.fromMillisecondsSinceEpoch(0);
    return CustomerSyncRecord(
      uid: '${json['uid'] ?? ''}'.trim(),
      name: '${json['name'] ?? ''}',
      phone: '${json['phone'] ?? ''}',
      tag: '${json['tag'] ?? ''}',
      rating: (json['rating'] as num?)?.toInt() ?? 1,
      createdAt: createdAt,
      note: rawNote is Map
          ? rawNote.map(
              (dynamic key, dynamic value) =>
                  MapEntry<String, dynamic>(key.toString(), value),
            )
          : <String, dynamic>{},
      version: (json['version'] as num?)?.toInt() ?? 0,
      updatedAt: DateTime.tryParse('${json['updatedAt'] ?? ''}') ?? createdAt,
      deletedAt: DateTime.tryParse('${json['deletedAt'] ?? ''}'),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'uid': uid,
        'name': name,
        'phone': phone,
        'tag': tag,
        'rating': rating,
        'createdAt': createdAt.toIso8601String(),
        'note': note,
        'version': version,
        'updatedAt': updatedAt.toIso8601String(),
        if (deletedAt != null) 'deletedAt': deletedAt!.toIso8601String(),
      };

  /// 手机本地专属的活动字段：仅本机展示、不上传 PC。
  /// 采纳 PC 数据时保留基座中的本地值，避免 PC 编辑把本机标记/拨号统计清空。
  static const List<String> _localActivityKeys = <String>[
    'dialed',
    'connected',
    'dur',
    'dialedAt',
    'dialCount',
    'dialTimes',
    'mark',
    'customerAt',
  ];

  /// 转成本地 Customer；保留原有本地 id（如果传了 base）。
  Customer toCustomer({Customer? base, String? uid}) {
    final Map<String, dynamic> data = Map<String, dynamic>.from(note);
    if (base != null) {
      final Map<String, dynamic> local = NumberMeta.raw(base);
      for (final String key in _localActivityKeys) {
        if (local.containsKey(key)) {
          data[key] = local[key];
        }
      }
    }
    data
      ..['uid'] = uid ?? this.uid
      ..['version'] = version
      ..['updatedAt'] = updatedAt.toIso8601String();
    if (deletedAt == null) {
      data.remove('deletedAt');
    } else {
      data['deletedAt'] = deletedAt!.toIso8601String();
    }
    final Customer customer = base ?? Customer();
    customer
      ..name = name
      ..phone = phone
      ..tag = tag
      ..rating = rating
      ..createdAt = createdAt
      ..note = jsonEncode(data);
    return customer;
  }
}

class SyncMergeResult {
  const SyncMergeResult({
    required this.toSave,
    required this.toPush,
    required this.remoteNewer,
    required this.localNewer,
  });

  /// 需要写回本地的记录（远端更新或远端新数据）。
  final List<Customer> toSave;

  /// 需要推送给远端的本地记录。
  final List<CustomerSyncRecord> toPush;

  final int remoteNewer;
  final int localNewer;
}

/// 以 UID 为锚点、按 updatedAt + version 做冲突合并的纯逻辑服务。
///
/// 规则：
/// - 远端没有、本地有：推送本地；
/// - 本地没有、远端有：落库远端；
/// - 两边都有：updatedAt 更新的一方胜出；时间相同则 version 大的一方胜出；
///   完全相同时以 PC Hub（远端）为准。
class CustomerSyncService {
  CustomerSyncService._();

  static List<CustomerSyncRecord> changesOf(
    List<Customer> customers, {
    DateTime? since,
  }) {
    final List<CustomerSyncRecord> records = <CustomerSyncRecord>[];
    for (final Customer customer in customers) {
      final CustomerSyncRecord record =
          CustomerSyncRecord.fromCustomer(customer);
      if (since != null && record.updatedAt.isBefore(since)) continue;
      records.add(record);
    }
    return records;
  }

  static SyncMergeResult mergeLocalWithRemote(
    List<Customer> local, {
    required List<CustomerSyncRecord> remote,
  }) {
    final List<CustomerContact> localContacts = <CustomerContact>[];
    final Map<String, Customer> localByUid = <String, Customer>{};
    for (final Customer customer in local) {
      final String uid = NumberMeta.uidOf(customer);
      if (uid.isEmpty) continue;
      localByUid[uid] = customer;
      localContacts.add(CustomerSyncRecord.fromCustomer(customer).toContact());
    }

    final CustomerMergeResult merged = CustomerSyncEngine.merge(
      local: localContacts,
      remote: remote
          .map((CustomerSyncRecord record) => record.toContact())
          .toList(growable: false),
    );

    final List<Customer> toSave = merged.toSave
        .map(
          (CustomerContact contact) => CustomerSyncRecord.fromContact(contact)
              .toCustomer(base: localByUid[contact.uid]),
        )
        .toList(growable: false);
    final List<CustomerSyncRecord> toPush = merged.toPush
        .map(CustomerSyncRecord.fromContact)
        .toList(growable: false);

    return SyncMergeResult(
      toSave: toSave,
      toPush: toPush,
      remoteNewer: merged.remoteNewer,
      localNewer: merged.localNewer,
    );
  }
}
