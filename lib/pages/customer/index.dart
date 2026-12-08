import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../components/CommonToast.dart';
import '../../components/CustomAppBar.dart';
import '../../components/CustomerTile.dart';
import '../../components/CustomerTypeBadge.dart';
import '../../constants/AppConstants.dart';
import '../../services/BatchService.dart';
import '../../services/CustomerBatchService.dart';
import '../../services/CustomerXlsxService.dart';
import '../../services/DialServiceEngine.dart';
import '../../services/NumberMeta.dart';
import '../../utils/CallUtils.dart';
import '../../viewmodels/BatchProvider.dart';
import '../../viewmodels/Customer.dart';
import '../../viewmodels/CustomerProvider.dart';
import '../../viewmodels/TagProvider.dart';
import 'CustomerImportPage.dart';

/// 客户排序字段（与需求列出的 11 项一致）
enum CustomerSortField {
  type,
  nextContact,
  contactAt,
  interval,
  name,
  plot,
  room,
  sex,
  area,
  phone1,
  phone2,
}

const Map<CustomerSortField, String> _sortFieldLabels =
    <CustomerSortField, String>{
  CustomerSortField.type: AppConstants.LABEL_CUSTOMER_TYPE,
  CustomerSortField.nextContact: AppConstants.LABEL_NEXT_CONTACT,
  CustomerSortField.contactAt: AppConstants.LABEL_CONTACT_TIME,
  CustomerSortField.interval: AppConstants.LABEL_INTERVAL_DAYS,
  CustomerSortField.name: '姓名',
  CustomerSortField.plot: AppConstants.LABEL_PLOT,
  CustomerSortField.room: AppConstants.LABEL_ROOM,
  CustomerSortField.sex: AppConstants.LABEL_SEX,
  CustomerSortField.area: AppConstants.LABEL_AREA,
  CustomerSortField.phone1: AppConstants.LABEL_PHONE1,
  CustomerSortField.phone2: AppConstants.LABEL_PHONE2,
};

/// 客户标签筛选（单选；「全部」= 不筛选）
final customerLabelFilterProvider =
    StateProvider<String>((ref) => AppConstants.LABEL_ALL_LABELS);

/// 客户搜索关键词（空字符串表示未搜索）
final customerSearchProvider = StateProvider<String>((ref) => '');

/// 搜索栏是否展开
final customerSearchVisibleProvider = StateProvider<bool>((ref) => false);

/// 排序字段：默认「下次联络」
final customerSortFieldProvider =
    StateProvider<CustomerSortField>((ref) => CustomerSortField.nextContact);

/// 排序方向：true 顺序（升序）/ false 逆序（降序）
final customerSortAscProvider = StateProvider<bool>((ref) => true);

/// 客户管理页面
class CustomerPage extends ConsumerStatefulWidget {
  const CustomerPage({super.key});

  @override
  ConsumerState<CustomerPage> createState() => _CustomerPageState();
}

class _CustomerPageState extends ConsumerState<CustomerPage> {
  bool _selecting = false;
  final Set<int> _selectedIds = <int>{};
  List<Customer> _visibleSnapshot = <Customer>[];

  @override
  Widget build(BuildContext context) {
    final WidgetRef ref = this.ref;
    final AsyncValue<List<Customer>> customerState =
        ref.watch(customerListProvider);
    final List<Customer> allCustomers =
        customerState.valueOrNull ?? const <Customer>[];
    final List<String> libraryTags =
        ref.watch(tagLibraryProvider).valueOrNull ?? AppConstants.PRESET_TAGS;
    final List<String> labelOptions =
        _buildLabelOptions(libraryTags, allCustomers);
    final String selectedLabel = ref.watch(customerLabelFilterProvider);
    final String effectiveLabel = labelOptions.contains(selectedLabel)
        ? selectedLabel
        : AppConstants.LABEL_ALL_LABELS;

    return Scaffold(
      appBar: CustomAppBar(
        title: '',
        showLeadingSearch: false,
        titleWidget:
            _buildLabelDropdown(context, ref, labelOptions, effectiveLabel),
        actions: <Widget>[
          AppBarButton(
            icon: ref.watch(customerSearchVisibleProvider)
                ? Icons.close
                : Icons.search,
            label: AppConstants.LABEL_SEARCH,
            onPressed: () => _toggleSearch(ref),
          ),
          AppBarButton(
            icon: Icons.file_upload_outlined,
            label: AppConstants.LABEL_IMPORT_CUSTOMERS,
            onPressed: () => _import(context),
          ),
          AppBarButton(
            icon: Icons.ios_share,
            label: AppConstants.LABEL_EXPORT_CUSTOMERS,
            onPressed: () => _export(context, ref),
          ),
          AppBarButton(
            icon: Icons.person_add_alt_1_outlined,
            label: AppConstants.LABEL_ADD,
            onPressed: () => context.push('/customer/add'),
          ),
        ],
      ),
      body: _buildBody(
        context,
        ref,
        customerState,
        effectiveLabel,
      ),
    );
  }

  /// 可选标签 = 客户（默认）+ 标签库（预设 + 自定义）+ 现有客户身上出现过的标签
  List<String> _buildLabelOptions(
    List<String> libraryTags,
    List<Customer> customers,
  ) {
    final List<String> options = <String>[];
    void add(String value) {
      final String label = value.trim();
      if (label.isEmpty ||
          label == AppConstants.LABEL_ALL_LABELS ||
          options.contains(label)) {
        return;
      }
      options.add(label);
    }

    add(AppConstants.DEFAULT_LABEL);
    for (final String tag in libraryTags) {
      add(tag);
    }
    for (final Customer customer in customers) {
      add(NumberMeta.labelOf(customer));
    }
    return options;
  }

  Widget _buildLabelDropdown(
    BuildContext context,
    WidgetRef ref,
    List<String> options,
    String selected,
  ) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final List<DropdownMenuItem<String>> items = <DropdownMenuItem<String>>[
      DropdownMenuItem<String>(
        value: AppConstants.LABEL_ALL_LABELS,
        child: Text(
          '客户标签：${AppConstants.LABEL_ALL_LABELS}',
          style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: colorScheme.onSurface),
        ),
      ),
      ...options.map(
        (String label) => DropdownMenuItem<String>(
          value: label,
          child: Text(
            '客户标签：$label',
            style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurface),
          ),
        ),
      ),
    ];
    return DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        value: selected,
        isDense: true,
        icon: Icon(Icons.arrow_drop_down, color: colorScheme.onSurface),
        items: items,
        onChanged: (String? value) {
          if (value != null) {
            ref.read(customerLabelFilterProvider.notifier).state = value;
          }
        },
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    WidgetRef ref,
    AsyncValue<List<Customer>> customerState,
    String selectedLabel,
  ) {
    final String keyword =
        ref.watch(customerSearchProvider).trim().toLowerCase();
    final bool searchVisible = ref.watch(customerSearchVisibleProvider);
    final CustomerSortField field = ref.watch(customerSortFieldProvider);
    final bool asc = ref.watch(customerSortAscProvider);

    return Column(
      children: <Widget>[
        if (searchVisible)
          _CustomerSearchBar(
            initialValue: ref.watch(customerSearchProvider),
            onChanged: (String value) =>
                ref.read(customerSearchProvider.notifier).state = value,
          ),
        _buildSortBar(context, ref, field, asc),
        Expanded(
          child: customerState.when(
            data: (List<Customer> customers) {
              final List<Customer> visible = customers
                  .whereType<Customer>()
                  .where(NumberMeta.isCustomer)
                  .where((Customer c) =>
                      selectedLabel == AppConstants.LABEL_ALL_LABELS ||
                      NumberMeta.labelOf(c) == selectedLabel)
                  .where((Customer c) => _matchesKeyword(c, keyword))
                  .toList();
              final List<Customer> sorted = <Customer>[...visible]
                ..sort((Customer a, Customer b) => _compare(a, b, field, asc));
              _visibleSnapshot = sorted;

              if (sorted.isEmpty) {
                final bool filtered = keyword.isNotEmpty ||
                    selectedLabel != AppConstants.LABEL_ALL_LABELS;
                return _buildEmpty(context, ref, filtered);
              }
              return ListView.builder(
                padding: const EdgeInsets.only(bottom: 8),
                itemCount: sorted.length,
                itemBuilder: (BuildContext context, int index) {
                  final Customer customer = sorted[index];
                  return CustomerTile(
                    customer: customer,
                    selected:
                        _selecting ? _selectedIds.contains(customer.id) : null,
                    onSelectChanged: _selecting
                        ? (bool value) => _toggleSelect(customer)
                        : null,
                    onTap: () {
                      if (_selecting) {
                        _toggleSelect(customer);
                        return;
                      }
                      context.push('/customer/profile', extra: customer);
                    },
                    onLongPress: _selecting
                        ? null
                        : () => _showCustomerActions(context, ref, customer),
                  );
                },
              );
            },
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (Object error, StackTrace stack) =>
                Center(child: Text('${AppConstants.MSG_LOADING_ERROR}$error')),
          ),
        ),
        if (_selecting) _buildSelectionBar(context),
      ],
    );
  }

  Widget _buildSortBar(
    BuildContext context,
    WidgetRef ref,
    CustomerSortField field,
    bool asc,
  ) {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 2),
      child: Row(
        children: <Widget>[
          TextButton.icon(
            onPressed: () => _showSortSheet(context, ref),
            icon: const Icon(Icons.sort, size: 18),
            label: Text(
              '${AppConstants.LABEL_SORT}：${_sortFieldLabels[field]} ${asc ? '↑' : '↓'}',
              style: const TextStyle(fontSize: 14),
            ),
          ),
          const Spacer(),
          TextButton(
            onPressed: () {
              setState(() {
                _selecting = !_selecting;
                _selectedIds.clear();
              });
            },
            child: Text(
              _selecting
                  ? AppConstants.BTN_CANCEL
                  : AppConstants.LABEL_BATCH_SELECT,
              style: const TextStyle(fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showSortSheet(BuildContext context, WidgetRef ref) async {
    CustomerSortField field = ref.read(customerSortFieldProvider);
    bool asc = ref.read(customerSortAscProvider);
    final (CustomerSortField, bool)? result =
        await showModalBottomSheet<(CustomerSortField, bool)>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setLocal) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text('排序方式',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold)),
                    ),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: _directionButton(
                            AppConstants.LABEL_SORT_ASC,
                            asc,
                            () => setLocal(() => asc = true),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _directionButton(
                            AppConstants.LABEL_SORT_DESC,
                            !asc,
                            () => setLocal(() => asc = false),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 360),
                      child: ListView(
                        shrinkWrap: true,
                        children: _sortFieldLabels.entries
                            .map(
                              (MapEntry<CustomerSortField, String> e) =>
                                  ListTile(
                                title: Text(e.value),
                                trailing: e.key == field
                                    ? const Icon(Icons.check)
                                    : null,
                                onTap: () => setLocal(() => field = e.key),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      height: 44,
                      child: FilledButton(
                        onPressed: () =>
                            Navigator.of(sheetContext).pop((field, asc)),
                        child: const Text(AppConstants.BTN_CONFIRM),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    if (result == null) return;
    ref.read(customerSortFieldProvider.notifier).state = result.$1;
    ref.read(customerSortAscProvider.notifier).state = result.$2;
  }

  Widget _directionButton(String label, bool selected, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Container(
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? AppColors.PRIMARY : Colors.transparent,
          border: Border.all(color: AppColors.PRIMARY),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : AppColors.PRIMARY,
          ),
        ),
      ),
    );
  }

  int _compare(
    Customer a,
    Customer b,
    CustomerSortField field,
    bool asc,
  ) {
    int result;
    switch (field) {
      case CustomerSortField.type:
        result = NumberMeta.typeOf(a).compareTo(NumberMeta.typeOf(b));
        break;
      case CustomerSortField.nextContact:
        result =
            NumberMeta.nextContactOf(a).compareTo(NumberMeta.nextContactOf(b));
        break;
      case CustomerSortField.contactAt:
        result = NumberMeta.effectiveContactAtOf(a)
            .compareTo(NumberMeta.effectiveContactAtOf(b));
        break;
      case CustomerSortField.interval:
        result = NumberMeta.intervalDaysOf(a)
            .compareTo(NumberMeta.intervalDaysOf(b));
        break;
      case CustomerSortField.name:
        result = _nameText(a).compareTo(_nameText(b));
        break;
      case CustomerSortField.plot:
        result = NumberMeta.plotOf(a).compareTo(NumberMeta.plotOf(b));
        break;
      case CustomerSortField.room:
        result = NumberMeta.roomOf(a).compareTo(NumberMeta.roomOf(b));
        break;
      case CustomerSortField.sex:
        result = NumberMeta.sexOf(a).compareTo(NumberMeta.sexOf(b));
        break;
      case CustomerSortField.area:
        result = _compareArea(NumberMeta.areaOf(a), NumberMeta.areaOf(b));
        break;
      case CustomerSortField.phone1:
        result = a.phone.compareTo(b.phone);
        break;
      case CustomerSortField.phone2:
        result = (NumberMeta.backupPhoneOf(a) ?? '')
            .compareTo(NumberMeta.backupPhoneOf(b) ?? '');
        break;
    }
    return asc ? result : -result;
  }

  String _nameText(Customer customer) {
    final String name = customer.name.trim();
    if (name.isEmpty || name == customer.phone.trim()) return '';
    return name.toLowerCase();
  }

  int _compareArea(String a, String b) {
    final double? da = double.tryParse(a);
    final double? db = double.tryParse(b);
    if (da != null && db != null) return da.compareTo(db);
    if (da != null) return -1;
    if (db != null) return 1;
    return a.compareTo(b);
  }

  Widget _buildEmpty(BuildContext context, WidgetRef ref, bool filtered) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Text(
            filtered
                ? AppConstants.MSG_NO_SEARCH_RESULT
                : AppConstants.MSG_NO_CUSTOMER_DATA,
            style:
                TextStyle(color: colorScheme.onSurface.withValues(alpha: 0.5)),
          ),
          if (filtered) ...<Widget>[
            const SizedBox(height: 12),
            TextButton(
              onPressed: () {
                ref.read(customerSearchProvider.notifier).state = '';
                ref.read(customerSearchVisibleProvider.notifier).state = false;
                ref.read(customerLabelFilterProvider.notifier).state =
                    AppConstants.LABEL_ALL_LABELS;
              },
              child: const Text(AppConstants.LABEL_CLEAR_FILTER),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSelectionBar(BuildContext context) {
    final List<Customer> visible = _visibleSnapshot;
    final bool allSelected = visible.isNotEmpty &&
        visible.every((Customer e) => _selectedIds.contains(e.id));
    return SafeArea(
      top: false,
      child: Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
        child: Row(
          children: <Widget>[
            Text(
              '${AppConstants.LABEL_SELECTED_COUNT} ${_selectedIds.length} 个',
              style: const TextStyle(fontSize: 14),
            ),
            TextButton(
              onPressed: () => _toggleSelectAll(visible),
              child: Text(
                allSelected ? '取消全选' : AppConstants.LABEL_SELECT_ALL_CURRENT,
              ),
            ),
            const Spacer(),
            FilledButton.icon(
              onPressed: _selectedIds.isEmpty ? null : _showBatchActions,
              icon: const Icon(Icons.tune, size: 18),
              label: const Text(AppConstants.LABEL_BATCH_OPERATION),
            ),
          ],
        ),
      ),
    );
  }

  void _toggleSelect(Customer customer) {
    setState(() {
      if (!_selectedIds.add(customer.id)) {
        _selectedIds.remove(customer.id);
      }
    });
  }

  void _toggleSelectAll(List<Customer> visible) {
    setState(() {
      final bool allSelected = visible.isNotEmpty &&
          visible.every((Customer e) => _selectedIds.contains(e.id));
      if (allSelected) {
        _selectedIds.removeAll(visible.map((Customer e) => e.id));
      } else {
        _selectedIds.addAll(visible.map((Customer e) => e.id));
      }
    });
  }

  List<Customer> _selectedCustomers() {
    final List<Customer> all =
        ref.read(customerListProvider).valueOrNull ?? const <Customer>[];
    return all
        .where((Customer customer) => _selectedIds.contains(customer.id))
        .toList();
  }

  Future<void> _showBatchActions() async {
    final List<Customer> selected = _selectedCustomers();
    if (selected.isEmpty) {
      CommonToast.show(AppConstants.MSG_SELECT_CUSTOMER_FIRST,
          context: context);
      return;
    }
    final _BatchAction? action = await showModalBottomSheet<_BatchAction>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 2, 18, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '${AppConstants.LABEL_BATCH_OPERATION} '
                    '${AppConstants.LABEL_BATCH_MENU_SEPARATOR} '
                    '${AppConstants.LABEL_SELECTED_COUNT} ${selected.length} 个',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              const Divider(height: 1),
              _batchMenuTile(
                icon: Icons.delete_outline,
                title: AppConstants.LABEL_BATCH_DELETE_CUSTOMERS,
                subtitle: AppConstants.LABEL_BATCH_DELETE_SUBTITLE,
                danger: true,
                onTap: () =>
                    Navigator.of(sheetContext).pop(_BatchAction.delete),
              ),
              const Divider(height: 1),
              _batchMenuTile(
                icon: Icons.category_outlined,
                title: AppConstants.LABEL_BATCH_SET_TYPE,
                subtitle: AppConstants.LABEL_BATCH_TYPE_SUBTITLE,
                onTap: () => Navigator.of(sheetContext).pop(_BatchAction.type),
              ),
              _batchMenuTile(
                icon: Icons.event_repeat,
                title: AppConstants.LABEL_BATCH_SET_INTERVAL,
                subtitle: AppConstants.LABEL_BATCH_INTERVAL_SUBTITLE,
                onTap: () =>
                    Navigator.of(sheetContext).pop(_BatchAction.interval),
              ),
              _batchMenuTile(
                icon: Icons.sell_outlined,
                title: AppConstants.LABEL_BATCH_SET_LABEL,
                subtitle: AppConstants.LABEL_BATCH_LABEL_SUBTITLE,
                onTap: () => Navigator.of(sheetContext).pop(_BatchAction.label),
              ),
              _batchMenuTile(
                icon: Icons.playlist_add,
                title: AppConstants.LABEL_BATCH_JOIN_DIAL,
                subtitle: AppConstants.LABEL_BATCH_JOIN_SUBTITLE,
                accent: true,
                onTap: () => Navigator.of(sheetContext).pop(_BatchAction.join),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (action == null || !mounted) return;
    switch (action) {
      case _BatchAction.delete:
        await _batchDeleteSelected(selected);
        break;
      case _BatchAction.type:
        await _batchSetType(selected);
        break;
      case _BatchAction.interval:
        await _batchSetInterval(selected);
        break;
      case _BatchAction.label:
        await _batchSetLabel(selected);
        break;
      case _BatchAction.join:
        await _addSelectedToTask();
        break;
    }
  }

  Widget _batchMenuTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool danger = false,
    bool accent = false,
  }) {
    final Color color = danger
        ? AppColors.ERROR
        : accent
            ? AppColors.PRIMARY
            : AppColors.TEXT_PRIMARY;
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 15,
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(fontSize: 12, color: AppColors.TEXT_SECONDARY),
      ),
      trailing: Icon(Icons.chevron_right, size: 20, color: color),
      onTap: onTap,
    );
  }

  Future<void> _batchSetType(List<Customer> selected) async {
    final String? type = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: <Widget>[
              const Padding(
                padding: EdgeInsets.fromLTRB(18, 4, 18, 8),
                child: Text(
                  AppConstants.LABEL_BATCH_SET_TYPE,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
              ),
              ...AppConstants.CUSTOMER_TYPES.map(
                (String type) => ListTile(
                  leading: CustomerTypeBadge(type: type, fontSize: 13),
                  title: Text('$type 类'),
                  onTap: () => Navigator.of(sheetContext).pop(type),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (type == null || !mounted) return;
    for (final Customer customer in selected) {
      NumberMeta.setType(customer, type);
    }
    await ref
        .read(customerListProvider.notifier)
        .updateCustomersInPlace(selected);
    if (!mounted) return;
    CommonToast.success(
      AppConstants.msgBatchTypeUpdated(selected.length),
      context: context,
    );
  }

  Future<void> _batchSetInterval(List<Customer> selected) async {
    final int? days = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: <Widget>[
              const Padding(
                padding: EdgeInsets.fromLTRB(18, 4, 18, 8),
                child: Text(
                  AppConstants.LABEL_BATCH_SET_INTERVAL,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
              ),
              ...AppConstants.BATCH_INTERVAL_CHOICES.map(
                (int days) => ListTile(
                  leading: const Icon(Icons.event_repeat),
                  title: Text('$days${AppConstants.LABEL_DAYS_SUFFIX}'),
                  onTap: () => Navigator.of(sheetContext).pop(days),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (days == null || !mounted) return;
    for (final Customer customer in selected) {
      NumberMeta.setContactPlan(customer, intervalDays: days);
    }
    await ref
        .read(customerListProvider.notifier)
        .updateCustomersInPlace(selected);
    if (!mounted) return;
    CommonToast.success(
      AppConstants.msgBatchIntervalUpdated(selected.length),
      context: context,
    );
  }

  Future<void> _batchSetLabel(List<Customer> selected) async {
    final List<String> libraryTags =
        ref.read(tagLibraryProvider).valueOrNull ?? AppConstants.PRESET_TAGS;
    final List<String> labels = _buildLabelOptions(libraryTags, selected);
    final String? label = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: <Widget>[
              const Padding(
                padding: EdgeInsets.fromLTRB(18, 4, 18, 8),
                child: Text(
                  AppConstants.LABEL_BATCH_SET_LABEL,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
              ),
              ...labels.map(
                (String value) => ListTile(
                  leading: const Icon(Icons.sell_outlined),
                  title: Text(value),
                  onTap: () => Navigator.of(sheetContext).pop(value),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (label == null || !mounted) return;
    for (final Customer customer in selected) {
      NumberMeta.setLabel(customer, label);
    }
    await ref
        .read(customerListProvider.notifier)
        .updateCustomersInPlace(selected);
    if (!mounted) return;
    CommonToast.success(
      AppConstants.msgBatchLabelUpdated(selected.length),
      context: context,
    );
  }

  Future<void> _batchDeleteSelected(List<Customer> selected) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text(AppConstants.LABEL_BATCH_DELETE_CUSTOMERS),
        content: Text(AppConstants.msgBatchDeleteConfirm(selected.length)),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text(AppConstants.BTN_CANCEL),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              '删除',
              style: TextStyle(color: AppColors.ERROR),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref
        .read(customerListProvider.notifier)
        .deleteCustomers(selected.map((Customer e) => e.id).toList());
    if (!mounted) return;
    setState(() {
      _selecting = false;
      _selectedIds.clear();
    });
    CommonToast.success(
      AppConstants.msgBatchDeleted(selected.length),
      context: context,
    );
  }

  Future<void> _addSelectedToTask() async {
    if (ref.read(dialEngineProvider).running) {
      CommonToast.show('当前有拨号任务进行中，请先停止', context: context);
      return;
    }
    final List<Customer> selected =
        (ref.read(customerListProvider).valueOrNull ?? const <Customer>[])
            .where((Customer c) => _selectedIds.contains(c.id))
            .toList();
    if (selected.isEmpty) {
      CommonToast.show(AppConstants.MSG_SELECT_CUSTOMER_FIRST,
          context: context);
      return;
    }
    final _BatchAddRequest? request = await _showBatchAddSheet(selected);
    if (request == null || !mounted) return;

    final List<DialBatch> batches =
        ref.read(batchProvider).valueOrNull ?? const <DialBatch>[];
    DialBatch? target;
    if (request.batchId != null) {
      for (final DialBatch batch in batches) {
        if (batch.id == request.batchId) {
          target = batch;
          break;
        }
      }
    }

    final List<Customer> existing = target == null
        ? <Customer>[]
        : await ref
            .read(customerListProvider.notifier)
            .customersOfBatch(target.id);
    final Set<String> existingPhones =
        existing.map((Customer e) => e.phone).toSet();

    bool created = false;
    if (target == null) {
      target = await ref.read(batchProvider.notifier).create(
            name: request.name ?? '客户任务',
            total: 0,
          );
      created = true;
    }

    final BatchAddResult result = CustomerBatchService.build(
      customers: selected,
      batchId: target.id,
      batchName: target.name,
      now: DateTime.now(),
      includePhone2: request.includePhone2,
      existingPhones: existingPhones,
    );
    if (result.added == 0) {
      if (created) {
        await ref.read(batchProvider.notifier).delete(target.id);
      }
      if (mounted) {
        CommonToast.show(AppConstants.MSG_NO_PHONE_TO_ADD, context: context);
      }
      return;
    }

    await ref
        .read(customerListProvider.notifier)
        .importCustomers(result.records);
    await ref.read(batchProvider.notifier).setTotal(
          target.id,
          (created ? 0 : target.total) + result.added,
        );
    if (!mounted) return;
    setState(() {
      _selecting = false;
      _selectedIds.clear();
    });
    CommonToast.success('已加入 ${result.added} 个号码', context: context);
  }

  Future<_BatchAddRequest?> _showBatchAddSheet(
    List<Customer> selected,
  ) async {
    final TextEditingController nameController = TextEditingController(
      text: '客户任务 ${DateFormat('yyyy/MM/dd HH:mm').format(DateTime.now())}',
    );
    final List<DialBatch> batches =
        ref.read(batchProvider).valueOrNull ?? const <DialBatch>[];
    String? batchId;
    bool includePhone2 = true;

    final _BatchAddRequest? result =
        await showModalBottomSheet<_BatchAddRequest>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setLocal) {
            final int preview = CustomerBatchService.countAvailable(
              customers: selected,
              includePhone2: includePhone2,
            );
            return SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  0,
                  16,
                  16 + MediaQuery.of(context).viewInsets.bottom,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        AppConstants.LABEL_ADD_TO_DIAL_TASK,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: '__new__',
                      decoration: const InputDecoration(
                        labelText: '加入目标',
                        isDense: true,
                      ),
                      items: <DropdownMenuItem<String>>[
                        const DropdownMenuItem<String>(
                          value: '__new__',
                          child: Text(AppConstants.LABEL_NEW_TASK),
                        ),
                        ...batches.map(
                          (DialBatch batch) => DropdownMenuItem<String>(
                            value: batch.id,
                            child: Text(
                              '${AppConstants.LABEL_EXISTING_TASK}：${batch.name}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: (String? value) {
                        setLocal(() {
                          batchId = value == '__new__' ? null : value;
                        });
                      },
                    ),
                    if (batchId == null) ...<Widget>[
                      const SizedBox(height: 8),
                      TextField(
                        controller: nameController,
                        decoration: const InputDecoration(
                          labelText: AppConstants.LABEL_TASK_NAME,
                          isDense: true,
                        ),
                      ),
                    ],
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: includePhone2,
                      onChanged: (bool? value) =>
                          setLocal(() => includePhone2 = value ?? true),
                      title: const Text(AppConstants.LABEL_INCLUDE_PHONE2),
                    ),
                    Text(
                      '客户 ${selected.length} 个，共加入 $preview 个号码',
                      style: const TextStyle(
                        fontSize: 14,
                        color: AppColors.TEXT_SECONDARY,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.of(sheetContext).pop(),
                            child: const Text(AppConstants.BTN_CANCEL),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton(
                            onPressed: () => Navigator.of(sheetContext).pop(
                              _BatchAddRequest(
                                batchId: batchId,
                                name: nameController.text.trim(),
                                includePhone2: includePhone2,
                              ),
                            ),
                            child: const Text(AppConstants.BTN_CONFIRM),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    nameController.dispose();
    return result;
  }

  void _toggleSearch(WidgetRef ref) {
    final bool next = !ref.read(customerSearchVisibleProvider);
    ref.read(customerSearchVisibleProvider.notifier).state = next;
    if (!next) ref.read(customerSearchProvider.notifier).state = '';
  }

  Future<void> _import(BuildContext context) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (BuildContext context) => const CustomerImportPage(),
      ),
    );
  }

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final List<Customer> customers =
        (ref.read(customerListProvider).valueOrNull ?? const <Customer>[])
            .where(NumberMeta.isCustomer)
            .toList();
    if (customers.isEmpty) {
      CommonToast.show(AppConstants.MSG_EXPORT_EMPTY, context: context);
      return;
    }
    // 导出全部客户（不受当前标签筛选影响），工作表顺序：客户 → 预设 → 自定义
    final List<String> libraryTags =
        ref.read(tagLibraryProvider).valueOrNull ?? AppConstants.PRESET_TAGS;
    final List<String> labelOrder = _buildLabelOptions(libraryTags, customers);
    final bytes =
        CustomerXlsxService.buildBytes(customers, labelOrder: labelOrder);
    final String fileName =
        '客户_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.xlsx';
    final String? saved = await CustomerXlsxService.save(bytes, fileName);
    if (!context.mounted) return;
    if (saved == null) {
      CommonToast.show(AppConstants.MSG_EXPORT_UNSUPPORTED, context: context);
      return;
    }
    CommonToast.success('已导出 ${customers.length} 个客户到 $saved',
        context: context);
  }

  Future<void> _showCustomerActions(
    BuildContext context,
    WidgetRef ref,
    Customer customer,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ListTile(
                leading: const Icon(Icons.call_outlined),
                title: const Text('拨打'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  CallUtils.makeCall(context, customer.phone);
                },
              ),
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('编辑'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  context.push('/customer/edit', extra: customer);
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('删除'),
                textColor: Theme.of(context).colorScheme.error,
                iconColor: Theme.of(context).colorScheme.error,
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await _confirmDelete(context, ref, customer);
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    Customer customer,
  ) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('删除客户'),
        content: Text('确定删除「${customer.name}」吗？'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(AppConstants.BTN_CANCEL),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(customerListProvider.notifier).deleteCustomer(customer.id);
  }
}

/// 客户搜索匹配：姓名 / 电话 / 备注（不区分大小写）
bool _matchesKeyword(Customer customer, String keyword) {
  if (keyword.isEmpty) return true;
  if (customer.name.toLowerCase().contains(keyword)) return true;
  if (customer.phone.toLowerCase().contains(keyword)) return true;
  final String? remark = NumberMeta.remarkOf(customer);
  return remark != null && remark.toLowerCase().contains(keyword);
}

/// 客户列表搜索栏（展开时实时过滤）
class _CustomerSearchBar extends StatefulWidget {
  const _CustomerSearchBar({
    required this.initialValue,
    required this.onChanged,
  });

  final String initialValue;
  final ValueChanged<String> onChanged;

  @override
  State<_CustomerSearchBar> createState() => _CustomerSearchBarState();
}

class _CustomerSearchBarState extends State<_CustomerSearchBar> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: TextField(
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.search,
        onChanged: (String value) {
          widget.onChanged(value);
          setState(() {});
        },
        decoration: InputDecoration(
          isDense: true,
          hintText: AppConstants.HINT_SEARCH_CUSTOMER,
          prefixIcon: const Icon(Icons.search, size: 18),
          suffixIcon: _controller.text.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.clear, size: 18),
                  onPressed: () {
                    _controller.clear();
                    widget.onChanged('');
                    setState(() {});
                  },
                ),
          filled: true,
          fillColor: colorScheme.surfaceContainerHighest,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide.none,
          ),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
      ),
    );
  }
}

/// 批量操作菜单项
enum _BatchAction { delete, type, interval, label, join }

/// 批量加入任务的弹窗返回值
class _BatchAddRequest {
  const _BatchAddRequest({
    required this.batchId,
    required this.name,
    required this.includePhone2,
  });

  /// null 表示新建任务
  final String? batchId;
  final String? name;
  final bool includePhone2;
}
