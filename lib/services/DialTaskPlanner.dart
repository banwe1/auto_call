import 'package:auto_call_contract/auto_call_contract.dart' as contract;

import '../viewmodels/Customer.dart';

/// 一条可执行的拨号任务项（已解析出最终号码与本地关联联系人）。
class DialTaskPlanItem {
  const DialTaskPlanItem({
    required this.phone,
    required this.name,
    required this.uid,
    this.profile,
  });

  /// 最终用于拨号的号码：优先任务下发的 phone，其次本地联系人 phone。
  final String phone;

  /// 展示名称：任务名称 → 本地联系人名称 → 号码。
  final String name;

  /// PC 下发任务里的联系人 UID（可能为空）。
  final String uid;

  /// 本地能匹配到的联系人；为空表示这是纯任务号码，没有资料可回写。
  final Customer? profile;
}

/// 拨号任务规划结果。
class DialTaskPlan {
  const DialTaskPlan({
    required this.items,
    required this.skippedEmpty,
    required this.skippedDuplicate,
  });

  final List<DialTaskPlanItem> items;

  /// 没有有效号码而跳过的数量。
  final int skippedEmpty;

  /// 号码重复而跳过的数量。
  final int skippedDuplicate;

  bool get isEmpty => items.isEmpty;
}

/// 把 PC 下发的 [contract.DialTask] 规划成本地可拨号项。
///
/// 只做纯数据计算，便于单测覆盖：不读存储、不启动原生服务。
class DialTaskPlanner {
  DialTaskPlanner._();

  /// 号码比对键：只保留数字，避免 `138-0000-0000` 与 `13800000000`
  /// 被当成两条任务。
  static String phoneKey(String value) {
    return value.replaceAll(RegExp(r'\D'), '');
  }

  static DialTaskPlan plan({
    required contract.DialTask task,
    required Map<String, Customer> byUid,
    Map<String, Customer> byPhone = const <String, Customer>{},
  }) {
    final List<DialTaskPlanItem> items = <DialTaskPlanItem>[];
    final Set<String> seen = <String>{};
    int skippedEmpty = 0;
    int skippedDuplicate = 0;

    for (final contract.DialTaskItem item in task.items) {
      final String uid = item.uid.trim();
      final Customer? profileByUid = uid.isEmpty ? null : byUid[uid];
      final String rawPhone = item.phone.trim();
      final String profilePhone = profileByUid?.phone.trim() ?? '';
      final String phone = rawPhone.isNotEmpty ? rawPhone : profilePhone;
      if (phone.isEmpty) {
        skippedEmpty += 1;
        continue;
      }

      final String key = phoneKey(phone);
      final String dedupeKey = key.isEmpty ? phone : key;
      if (!seen.add(dedupeKey)) {
        skippedDuplicate += 1;
        continue;
      }

      final Customer? profile = profileByUid ?? byPhone[dedupeKey];
      final String rawName = item.name.trim();
      final String profileName = profile?.name.trim() ?? '';
      final String name = rawName.isNotEmpty
          ? rawName
          : (profileName.isNotEmpty ? profileName : phone);

      items.add(
        DialTaskPlanItem(phone: phone, name: name, uid: uid, profile: profile),
      );
    }

    return DialTaskPlan(
      items: items,
      skippedEmpty: skippedEmpty,
      skippedDuplicate: skippedDuplicate,
    );
  }
}
