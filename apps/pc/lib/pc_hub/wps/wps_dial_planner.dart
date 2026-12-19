import 'wps_number_cleaner.dart';

/// 单台手机的分配计划：deviceId 与按轮次的号码分组。
class WpsDevicePlan {
  const WpsDevicePlan({required this.deviceId, required this.rounds});

  final String deviceId;

  /// 每轮号码列表；每轮不超过「单台单次发送上限」。
  final List<List<String>> rounds;
}

/// WPS 拨号计划结果。
class WpsPlanResult {
  const WpsPlanResult({
    required this.accepted,
    required this.duplicated,
    required this.rejected,
    required this.capacity,
    required this.truncated,
    required this.limitExceeded,
    required this.deviceTasks,
  });

  /// 实际纳入分配的号码（已去重、按容量/总数量截断，保持输入顺序）。
  final List<String> accepted;

  /// 因重复去掉的条数。
  final int duplicated;

  /// 非法号码（保留原始输入，供前端提示/审计）。
  final List<String> rejected;

  /// 容量：`perPhoneLimit * roundsPerPhone * 在线机数`；不限时为 -1。
  final int capacity;

  /// 因容量/总数量未纳入分配的有效号码数。
  final int truncated;

  /// `totalLimit` 是否超过所选手机容量（超过则整批拒绝）。
  final bool limitExceeded;

  /// 各手机的分轮任务。
  final List<WpsDevicePlan> deviceTasks;

  bool get isEmpty => accepted.isEmpty;
}

const int _kUnlimited = 1 << 30;

/// 计算所选手机总容量。`perPhoneLimit<=0` 视为单次不限（返回大值）。
int computeCapacity(int perPhoneLimit, int roundsPerPhone, int onlineCount) {
  if (onlineCount <= 0) return 0;
  if (perPhoneLimit <= 0) return _kUnlimited;
  return perPhoneLimit * roundsPerPhone * onlineCount;
}

/// 规范化/去重/过滤非法 → 按容量与总数量截断 → 轮转分配到各手机各轮次。
///
/// 规则：
/// - 非法号码进 [WpsPlanResult.rejected]，不占名额；
/// - 批内去重计入 [WpsPlanResult.duplicated]；
/// - 同号码只分配给一台手机（轮转）；
/// - 每台手机每轮不超过 `perPhoneLimit`（为 0 时一轮发完）；
/// - `totalLimit>0` 且超过容量时 [WpsPlanResult.limitExceeded] 为真。
WpsPlanResult validateAndPlan({
  required List<String> rawNumbers,
  required List<String> deviceIds,
  required int perPhoneLimit,
  required int roundsPerPhone,
  required int totalLimit,
}) {
  final List<String> valid = <String>[];
  final Set<String> seen = <String>{};
  final List<String> rejected = <String>[];
  int duplicated = 0;
  for (final String raw in rawNumbers) {
    final String phone = normalizePhone(raw);
    if (!isDialableNormalized(phone)) {
      rejected.add(raw);
      continue;
    }
    if (!seen.add(phone)) {
      duplicated++;
      continue;
    }
    valid.add(phone);
  }

  final int capacity = computeCapacity(
    perPhoneLimit,
    roundsPerPhone,
    deviceIds.length,
  );
  final bool limitExceeded =
      totalLimit > 0 && capacity != _kUnlimited && totalLimit > capacity;

  int allowed = valid.length;
  if (totalLimit > 0 && totalLimit < allowed) allowed = totalLimit;
  if (capacity != _kUnlimited && capacity < allowed) allowed = capacity;
  if (allowed < 0) allowed = 0;

  final List<String> accepted = valid.sublist(0, allowed);
  final int truncated = valid.length - allowed;

  final List<List<String>> buckets = List<List<String>>.generate(
    deviceIds.length,
    (_) => <String>[],
  );
  for (int i = 0; i < accepted.length; i++) {
    buckets[i % deviceIds.length].add(accepted[i]);
  }

  final List<WpsDevicePlan> deviceTasks = <WpsDevicePlan>[];
  for (int d = 0; d < deviceIds.length; d++) {
    final List<String> nums = buckets[d];
    if (nums.isEmpty) continue;
    final List<List<String>> rounds = <List<String>>[];
    if (perPhoneLimit <= 0) {
      rounds.add(nums);
    } else {
      for (int i = 0; i < nums.length; i += perPhoneLimit) {
        final int end = (i + perPhoneLimit < nums.length)
            ? i + perPhoneLimit
            : nums.length;
        rounds.add(nums.sublist(i, end));
      }
    }
    deviceTasks.add(WpsDevicePlan(deviceId: deviceIds[d], rounds: rounds));
  }

  return WpsPlanResult(
    accepted: accepted,
    duplicated: duplicated,
    rejected: rejected,
    capacity: capacity == _kUnlimited ? -1 : capacity,
    truncated: truncated,
    limitExceeded: limitExceeded,
    deviceTasks: deviceTasks,
  );
}
