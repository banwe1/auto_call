import '../viewmodels/Customer.dart';
import 'NumberMeta.dart';

/// 待联系筛选范围。
enum DueFilter { all, overdue, today, next7, next30 }

/// 待联系数量摘要。
class DueSummary {
  const DueSummary({
    required this.total,
    required this.overdue,
    required this.today,
    required this.next7,
  });

  final int total;
  final int overdue;
  final int today;
  final int next7;
}

/// 待联系工作台的纯逻辑服务（可单测）。
class DueCustomerService {
  DueCustomerService._();

  static DateTime dayStart(DateTime time) =>
      DateTime(time.year, time.month, time.day);

  static bool contains(
    Customer customer,
    DueFilter filter,
    DateTime now,
  ) =>
      containsNext(NumberMeta.nextContactOf(customer), filter, now);

  /// 基于已计算的下次联络时间筛选，供批量索引复用。
  static bool containsNext(
    DateTime next,
    DueFilter filter,
    DateTime now,
  ) {
    final DateTime today = dayStart(now);
    final DateTime tomorrow = today.add(const Duration(days: 1));
    switch (filter) {
      case DueFilter.all:
        return true;
      case DueFilter.overdue:
        return next.isBefore(today);
      case DueFilter.today:
        return !next.isBefore(today) && next.isBefore(tomorrow);
      case DueFilter.next7:
        return !next.isBefore(tomorrow) &&
            next.isBefore(today.add(const Duration(days: 7)));
      case DueFilter.next30:
        return !next.isBefore(tomorrow) &&
            next.isBefore(today.add(const Duration(days: 30)));
    }
  }

  static bool isOverdue(Customer customer, DateTime now) =>
      isOverdueNext(NumberMeta.nextContactOf(customer), now);

  static bool isOverdueNext(DateTime next, DateTime now) =>
      next.isBefore(dayStart(now));

  static String filterLabel(DueFilter filter) {
    switch (filter) {
      case DueFilter.all:
        return '全部';
      case DueFilter.overdue:
        return '逾期';
      case DueFilter.today:
        return '今日';
      case DueFilter.next7:
        return '未来7天';
      case DueFilter.next30:
        return '未来30天';
    }
  }

  static String statusLabel(Customer customer, DateTime now) =>
      statusLabelForNext(NumberMeta.nextContactOf(customer), now);

  /// 基于已计算的下次联络时间生成状态文案，供批量索引复用。
  static String statusLabelForNext(DateTime next, DateTime now) {
    final DateTime nextDay = dayStart(next);
    final DateTime today = dayStart(now);
    final int diff = nextDay.difference(today).inDays;
    if (diff < 0) return '逾期 ${-diff} 天';
    if (diff == 0) return '今天';
    return '$diff 天后';
  }

  static List<Customer> filter(
    List<Customer> customers, {
    required DueFilter filter,
    required DateTime now,
    String keyword = '',
  }) {
    final String key = keyword.trim().toLowerCase();
    final List<Customer> result = customers
        .where(NumberMeta.isCustomer)
        .where((Customer e) => !NumberMeta.isDeleted(e))
        .where((Customer e) => contains(e, filter, now))
        .where((Customer e) {
      if (key.isEmpty) return true;
      final String name = e.name.toLowerCase();
      final String phone2 = NumberMeta.backupPhoneOf(e) ?? '';
      final String remark = NumberMeta.remarkOf(e) ?? '';
      return name.contains(key) ||
          e.phone.contains(key) ||
          phone2.contains(key) ||
          remark.toLowerCase().contains(key);
    }).toList();
    result.sort((Customer a, Customer b) {
      final int byNext =
          NumberMeta.nextContactOf(a).compareTo(NumberMeta.nextContactOf(b));
      if (byNext != 0) return byNext;
      return a.name.compareTo(b.name);
    });
    return result;
  }

  static DueSummary summary(List<Customer> customers, DateTime now) {
    final List<Customer> valid = customers
        .where(NumberMeta.isCustomer)
        .where((Customer e) => !NumberMeta.isDeleted(e))
        .toList(growable: false);
    int overdue = 0;
    int today = 0;
    int next7 = 0;
    for (final Customer customer in valid) {
      if (contains(customer, DueFilter.overdue, now)) overdue++;
      if (contains(customer, DueFilter.today, now)) today++;
      if (contains(customer, DueFilter.next7, now)) next7++;
    }
    return DueSummary(
      total: valid.length,
      overdue: overdue,
      today: today,
      next7: next7,
    );
  }
}
