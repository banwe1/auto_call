import 'package:auto_call_pc/pc_hub/dial/dial_selection.dart';

/// 把号码按顺序轮询分配到多台手机，避免同一客户被两台手机各拨一次。
///
/// - [bucketCount] 台手机时返回 [bucketCount] 个分组；
/// - 单台手机等价于“全部给它”；
/// - 分配保持输入顺序：第 1 条给手机 A、第 2 条给 B、第 3 条回 A……。
List<List<T>> distributeItems<T>(List<T> items, int bucketCount) {
  if (bucketCount <= 0) return <List<T>>[];
  final List<List<T>> buckets = List<List<T>>.generate(
    bucketCount,
    (_) => <T>[],
  );
  for (int i = 0; i < items.length; i++) {
    buckets[i % bucketCount].add(items[i]);
  }
  return buckets;
}

/// 兼容旧命名：按候选类型分发。
List<List<DialCandidate>> distributeCandidates(
  List<DialCandidate> items,
  int bucketCount,
) => distributeItems<DialCandidate>(items, bucketCount);

