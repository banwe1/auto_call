import '../constants/AppConstants.dart';
import '../viewmodels/Customer.dart';
import 'DueCustomerService.dart';
import 'NumberMeta.dart';

/// 待联系列表的轻量索引项。
///
/// 一次构建后，筛选、摘要和列表展示都只读这些字段，
/// 不再对同一客户反复解析 `note`。
class DueCustomerEntry {
  const DueCustomerEntry({
    required this.customer,
    required this.label,
    required this.type,
    required this.nextContact,
    required this.searchText,
    required this.backupPhone,
  });

  final Customer customer;
  final String label;
  final String type;
  final DateTime nextContact;
  final String searchText;
  final String? backupPhone;
}

/// 待联系页内存索引。
class DueCustomerIndex {
  DueCustomerIndex._({
    required this.all,
    required this.byLabel,
    required this.labels,
  });

  static final DueCustomerIndex empty = DueCustomerIndex._(
    all: const <DueCustomerEntry>[],
    byLabel: const <String, List<DueCustomerEntry>>{},
    labels: const <String>[],
  );

  /// 已按下次联络时间升序排列的全部真实客户。
  final List<DueCustomerEntry> all;

  /// 按客户标签分组的索引项，组内顺序同样已排序。
  final Map<String, List<DueCustomerEntry>> byLabel;

  /// 实际出现过的标签，按首次出现顺序。
  final List<String> labels;

  int get total => all.length;

  List<DueCustomerEntry> entriesOf(String label) {
    if (label == AppConstants.LABEL_ALL_LABELS) return all;
    return byLabel[label] ?? const <DueCustomerEntry>[];
  }

  int countOf(String label) => entriesOf(label).length;

  List<DueCustomerEntry> filter({
    required String label,
    required DueFilter due,
    required DateTime now,
    String keyword = '',
  }) {
    final List<DueCustomerEntry> source = entriesOf(label);
    final String key = keyword.trim().toLowerCase();
    if (due == DueFilter.all && key.isEmpty) return source;
    final DateTime today = DueCustomerService.dayStart(now);
    final DateTime tomorrow = today.add(const Duration(days: 1));
    final DateTime next7End = today.add(const Duration(days: 7));
    final DateTime next30End = today.add(const Duration(days: 30));
    bool matchesDue(DateTime next) {
      switch (due) {
        case DueFilter.all:
          return true;
        case DueFilter.overdue:
          return next.isBefore(today);
        case DueFilter.today:
          return !next.isBefore(today) && next.isBefore(tomorrow);
        case DueFilter.next7:
          return !next.isBefore(tomorrow) && next.isBefore(next7End);
        case DueFilter.next30:
          return !next.isBefore(tomorrow) && next.isBefore(next30End);
      }
    }

    return source
        .where((DueCustomerEntry entry) =>
            matchesDue(entry.nextContact) &&
            (key.isEmpty || entry.searchText.contains(key)))
        .toList(growable: false);
  }

  DueSummary summaryFor(String label, DateTime now) {
    final List<DueCustomerEntry> source = entriesOf(label);
    final DateTime today = DueCustomerService.dayStart(now);
    final DateTime tomorrow = today.add(const Duration(days: 1));
    final DateTime next7End = today.add(const Duration(days: 7));
    int overdue = 0;
    int todayCount = 0;
    int next7 = 0;
    for (final DueCustomerEntry entry in source) {
      final DateTime next = entry.nextContact;
      if (next.isBefore(today)) {
        overdue++;
      } else if (next.isBefore(tomorrow)) {
        todayCount++;
      } else if (next.isBefore(next7End)) {
        next7++;
      }
    }
    return DueSummary(
      total: source.length,
      overdue: overdue,
      today: todayCount,
      next7: next7,
    );
  }

  static DueCustomerIndex fromEntries(List<DueCustomerEntry> entries) {
    entries.sort((DueCustomerEntry a, DueCustomerEntry b) {
      final int byNext = a.nextContact.compareTo(b.nextContact);
      if (byNext != 0) return byNext;
      return a.customer.name.compareTo(b.customer.name);
    });
    final Map<String, List<DueCustomerEntry>> grouped =
        <String, List<DueCustomerEntry>>{};
    final List<String> labelOrder = <String>[];
    for (final DueCustomerEntry entry in entries) {
      final List<DueCustomerEntry> group = grouped.putIfAbsent(
        entry.label,
        () {
          labelOrder.add(entry.label);
          return <DueCustomerEntry>[];
        },
      );
      group.add(entry);
    }
    return DueCustomerIndex._(
      all: List<DueCustomerEntry>.unmodifiable(entries),
      byLabel: <String, List<DueCustomerEntry>>{
        for (final MapEntry<String, List<DueCustomerEntry>> e
            in grouped.entries)
          e.key: List<DueCustomerEntry>.unmodifiable(e.value),
      },
      labels: List<String>.unmodifiable(labelOrder),
    );
  }
}

/// 负责把客户列表转换为待联系索引。
class DueCustomerIndexService {
  DueCustomerIndexService._();

  static const int chunkSize = 2000;

  /// 同步构建，供单元测试和小数据量使用。
  static DueCustomerIndex build(List<Customer> customers) {
    final List<DueCustomerEntry> entries = <DueCustomerEntry>[];
    for (final Customer customer in customers) {
      final DueCustomerEntry? entry = _entryOf(customer);
      if (entry != null) entries.add(entry);
    }
    return DueCustomerIndex.fromEntries(entries);
  }

  /// 分批构建，1 万～5 万条时避免一次性长时间占用主线程。
  static Future<DueCustomerIndex> buildInChunks(
    List<Customer> customers,
  ) async {
    final List<DueCustomerEntry> entries = <DueCustomerEntry>[];
    for (int i = 0; i < customers.length; i++) {
      if (i > 0 && i % chunkSize == 0) {
        await Future<void>.delayed(Duration.zero);
      }
      final DueCustomerEntry? entry = _entryOf(customers[i]);
      if (entry != null) entries.add(entry);
    }
    return DueCustomerIndex.fromEntries(entries);
  }

  static DueCustomerEntry? _entryOf(Customer customer) {
    final Map<String, dynamic> data = NumberMeta.raw(customer);
    if (NumberMeta.isDeletedFromMeta(data) ||
        !NumberMeta.isCustomerFromMeta(data)) {
      return null;
    }
    final String backupPhone = _text(data['backupPhone']);
    final String remark = _text(data['remark']);
    final String searchText = <String>[
      customer.name,
      customer.phone,
      backupPhone,
      remark,
    ].where((String e) => e.trim().isNotEmpty).join(' ').toLowerCase();
    final dynamic typeValue = data['type'];
    return DueCustomerEntry(
      customer: customer,
      label: NumberMeta.labelFromMeta(customer, data),
      type: AppConstants.normalizeCustomerType(
        typeValue is String ? typeValue : '',
      ),
      nextContact: NumberMeta.nextContactFromMeta(customer, data),
      searchText: searchText,
      backupPhone: backupPhone.isEmpty ? null : backupPhone,
    );
  }

  static String _text(dynamic value) => value is String ? value.trim() : '';
}
