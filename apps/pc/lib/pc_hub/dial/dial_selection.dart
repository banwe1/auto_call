// ignore_for_file: prefer_initializing_formals

import 'package:auto_call_contract/auto_call_contract.dart';

/// 号码来自联系人的哪一列。
enum DialPhoneSource { phone1, phone2, phone3 }

extension DialPhoneSourceLabel on DialPhoneSource {
  /// 预览里“来源”列的展示文案（只读）。
  String get label => switch (this) {
    DialPhoneSource.phone1 => '电话1',
    DialPhoneSource.phone2 => '电话2',
    DialPhoneSource.phone3 => '电话3',
  };

  /// 预览顺序：电话1 → 电话2 → 电话3。
  int get order => index;
}

/// 一条待拨打候选（一个号码一行；同一客户可有多行）。
class DialCandidate {
  const DialCandidate({
    required this.uid,
    required this.name,
    required this.phone,
    required this.source,
  });

  final String uid;
  final String name;

  /// 已 trim 的号码。
  final String phone;
  final DialPhoneSource source;

  String get sourceLabel => source.label;

  DialTaskItem toItem() => DialTaskItem(uid: uid, phone: phone, name: name);

  @override
  bool operator ==(Object other) =>
      other is DialCandidate &&
      other.uid == uid &&
      other.phone == phone &&
      other.source == source;

  @override
  int get hashCode => Object.hash(uid, phone, source);

  @override
  String toString() => 'DialCandidate($uid, $phone, ${source.label})';
}

/// 有效号码判定：trim 后非空且至少 3 位数字。
///
/// 只过滤“无 / 无号码”这类明显占位符，保留原有“非空即可拨”的宽松口径。
bool isDialablePhone(String phone) {
  final String text = phone.trim();
  if (text.isEmpty) return false;
  int digits = 0;
  for (final int unit in text.codeUnits) {
    if (unit >= 0x30 && unit <= 0x39) digits++;
  }
  return digits >= 3;
}

/// 按传入顺序（从上到下）收集候选：每个客户取电话1/2/3 全部有效号码，
/// 同一号码全局去重，最多 [maxItems] 条。
///
/// **本函数不做任何排序**：调用方传入的 [orderedContacts] 就是最终展示顺序。
List<DialCandidate> buildDialPool(
  List<CustomerContact> orderedContacts, {
  required int maxItems,
}) {
  if (maxItems <= 0) return const <DialCandidate>[];
  final List<DialCandidate> result = <DialCandidate>[];
  final Set<String> seenPhones = <String>{};
  for (final CustomerContact contact in orderedContacts) {
    final List<(DialPhoneSource, String)> slots =
        <(DialPhoneSource, String)>[
          (DialPhoneSource.phone1, contact.phone),
          (DialPhoneSource.phone2, contact.phone2 ?? ''),
          (DialPhoneSource.phone3, '${contact.note['phone3'] ?? ''}'),
        ];
    for (final (DialPhoneSource source, String raw) in slots) {
      final String phone = raw.trim();
      if (!isDialablePhone(phone)) continue;
      if (!seenPhones.add(phone)) continue;
      result.add(
        DialCandidate(
          uid: contact.uid,
          name: contact.name,
          phone: phone,
          source: source,
        ),
      );
      if (result.length >= maxItems) return result;
    }
  }
  return result;
}

/// 拨号预览的选号计划：维持“本次发送 N 条 + 备用若干”的结构。
///
/// - 智能模式：候选池最多取 `2N` 条，前 N 条为本次发送，其余为备用。
///   删除一条时，备用队首自动补位，保持发送数量不变。
/// - 手动模式：候选池即所选客户的全部有效号码，无备用、删除后不补。
class DialSelectionPlan {
  DialSelectionPlan._({
    required List<DialCandidate> active,
    required List<DialCandidate> reserve,
    required this.targetCount,
    required this.smartMode,
  }) : _active = active, _reserve = reserve;

  /// 智能发送：从当前页签顺序取前 N 条，另备 N 条。
  factory DialSelectionPlan.smart(
    List<CustomerContact> orderedContacts,
    int targetCount,
  ) {
    final int target = targetCount.clamp(1, 999);
    final List<DialCandidate> pool = buildDialPool(
      orderedContacts,
      maxItems: target * 2,
    );
    return DialSelectionPlan._(
      active: pool.take(target).toList(growable: true),
      reserve: pool.skip(target).toList(growable: true),
      targetCount: target,
      smartMode: true,
    );
  }

  /// 手动选号：只包含所选客户的全部有效号码，不设上限、不设备用。
  factory DialSelectionPlan.manual(List<CustomerContact> orderedContacts) {
    final List<DialCandidate> pool = buildDialPool(
      orderedContacts,
      maxItems: 1 << 20,
    );
    return DialSelectionPlan._(
      active: List<DialCandidate>.of(pool),
      reserve: <DialCandidate>[],
      targetCount: pool.length,
      smartMode: false,
    );
  }

  final List<DialCandidate> _active;
  final List<DialCandidate> _reserve;
  final int targetCount;
  final bool smartMode;

  List<DialCandidate> get active => List<DialCandidate>.unmodifiable(_active);

  int get activeCount => _active.length;

  int get reserveCount => _reserve.length;

  bool get isEmpty => _active.isEmpty;

  /// 删除第 [index] 条：备用有货时用它补位（插回原位置，保持顺序）。
  void removeAt(int index) {
    if (index < 0 || index >= _active.length) return;
    _active.removeAt(index);
    if (_reserve.isNotEmpty) {
      _active.insert(index, _reserve.removeAt(0));
    }
  }

  List<DialTaskItem> toItems() =>
      _active.map((DialCandidate c) => c.toItem()).toList(growable: false);
}
