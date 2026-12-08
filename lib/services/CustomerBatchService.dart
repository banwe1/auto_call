import 'dart:convert';

import '../viewmodels/Customer.dart';
import 'NumberMeta.dart';

/// 批量加入自动拨号任务的结果
class BatchAddResult {
  const BatchAddResult({required this.records, required this.skipped});

  /// 待写入的任务号码记录（电话1/电话2 各一条）
  final List<Customer> records;

  /// 因号码重复被跳过的数量
  final int skipped;

  int get added => records.length;
}

/// 客户列表「加入自动拨号任务」的纯逻辑服务（可单测）。
///
/// 每个客户生成独立的号码记录，不移动原客户：
/// - 电话1 一条；
/// - 勾选时电话2 再一条（非空且不与电话1重复）。
///
/// 任务记录通过 note.profileId 关联原客户、note.phoneSlot 标记号码槽位，
/// 拨号结果由 DialServiceEngine 回写原客户的联络时间/上次通话。
class CustomerBatchService {
  CustomerBatchService._();

  static BatchAddResult build({
    required List<Customer> customers,
    required String batchId,
    required String batchName,
    required DateTime now,
    bool includePhone2 = true,
    Set<String> existingPhones = const <String>{},
  }) {
    final List<Customer> records = <Customer>[];
    final Set<String> seen = <String>{...existingPhones};
    int skipped = 0;

    for (final Customer source in customers) {
      final String phone1 = source.phone.trim();
      final List<(int, String)> phones = <(int, String)>[
        (1, phone1),
        if (includePhone2) (2, NumberMeta.backupPhoneOf(source) ?? ''),
      ];
      for (final (int slot, String phone) in phones) {
        if (phone.isEmpty) continue;
        if (slot == 2 && phone == phone1) continue;
        if (!seen.add(phone)) {
          skipped++;
          continue;
        }
        records.add(
          _taskRecord(
            source,
            phone: phone,
            phoneSlot: slot,
            batchId: batchId,
            batchName: batchName,
            now: now,
          ),
        );
      }
    }
    return BatchAddResult(records: records, skipped: skipped);
  }

  /// 仅计算可加入数量（不构造记录），用于弹窗预览
  static int countAvailable({
    required List<Customer> customers,
    bool includePhone2 = true,
    Set<String> existingPhones = const <String>{},
  }) {
    final Set<String> seen = <String>{...existingPhones};
    int count = 0;
    for (final Customer source in customers) {
      final String phone1 = source.phone.trim();
      final List<String> phones = <String>[
        phone1,
        if (includePhone2) NumberMeta.backupPhoneOf(source) ?? '',
      ];
      for (int i = 0; i < phones.length; i++) {
        final String phone = phones[i];
        if (phone.isEmpty) continue;
        if (i == 1 && phone == phone1) continue;
        if (seen.add(phone)) count++;
      }
    }
    return count;
  }

  static Customer _taskRecord(
    Customer source, {
    required String phone,
    required int phoneSlot,
    required String batchId,
    required String batchName,
    required DateTime now,
  }) {
    final Map<String, dynamic> sourceData = NumberMeta.raw(source);
    final Map<String, dynamic> note = <String, dynamic>{
      'batchId': batchId,
      'batch': batchName,
      'category': 'dial_task',
      'profileId': '${source.id}',
      'phoneSlot': phoneSlot,
    };
    for (final String key in <String>[
      'type',
      'plot',
      'room',
      'area',
      'sex',
      'remark',
      'contactAt',
      'intervalDays',
    ]) {
      final dynamic value = sourceData[key];
      if (value != null) note[key] = value;
    }
    final String? backupPhone = NumberMeta.backupPhoneOf(source);
    if (phoneSlot == 1 &&
        backupPhone != null &&
        backupPhone != source.phone.trim()) {
      note['backupPhone'] = backupPhone;
    }

    final String rawName = source.name.trim();
    final String name =
        rawName.isEmpty || rawName == source.phone.trim() ? phone : rawName;
    return Customer()
      ..name = name
      ..phone = phone
      ..tag = source.tag
      ..rating = source.rating
      ..createdAt = now
      ..note = jsonEncode(note);
  }
}
