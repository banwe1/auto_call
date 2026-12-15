import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../components/CommonToast.dart';
import '../../components/CustomerTypeBadge.dart';
import '../../components/DuplicatePhoneDialog.dart';
import '../../constants/AppConstants.dart';
import '../../services/CustomerBatchService.dart';
import '../../services/CustomerLabelOptions.dart';
import '../../services/DueCustomerIndexService.dart';
import '../../services/DueCustomerService.dart';
import '../../viewmodels/BatchProvider.dart';
import '../../viewmodels/Customer.dart';
import '../../viewmodels/CustomerProvider.dart';
import '../../viewmodels/TagProvider.dart';

const Color _accent = Color(0xFF3D7CF6);
const Color _textMain = Color(0xFF333333);
const Color _textSub = Color(0xFF999999);
const Color _pageBg = Color(0xFFF5F6F8);
const Color _danger = Color(0xFFE05B4D);
const Color _warning = Color(0xFFF59A23);

final Provider<List<Customer>> _todoCustomersProvider =
    Provider<List<Customer>>((ref) {
  return ref.watch(customerListProvider).valueOrNull ?? const <Customer>[];
});

final FutureProvider<DueCustomerIndex> _dueCustomerIndexProvider =
    FutureProvider<DueCustomerIndex>((ref) {
  final List<Customer> customers = ref.watch(_todoCustomersProvider);
  return DueCustomerIndexService.buildInChunks(customers);
});

class TodoPage extends ConsumerStatefulWidget {
  const TodoPage({super.key});

  @override
  ConsumerState<TodoPage> createState() => _TodoPageState();
}

class _TodoPageState extends ConsumerState<TodoPage> {
  DueFilter _filter = DueFilter.all;
  String _label = AppConstants.LABEL_ALL_LABELS;
  final ValueNotifier<Set<int>> _selected = ValueNotifier<Set<int>>(<int>{});
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;
  String _keyword = '';
  static final DateFormat _dateFormat = DateFormat('yyyy/MM/dd HH:mm');

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _selected.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<Customer>> customerState =
        ref.watch(customerListProvider);
    final AsyncValue<DueCustomerIndex> indexState =
        ref.watch(_dueCustomerIndexProvider);
    final List<String> libraryTags =
        ref.watch(tagLibraryProvider).valueOrNull ?? AppConstants.PRESET_TAGS;
    final DueCustomerIndex? index = indexState.valueOrNull;
    final List<String> labelOptions =
        index == null ? const <String>[] : _labelOptions(index, libraryTags);
    final String effectiveLabel =
        _label == AppConstants.LABEL_ALL_LABELS || labelOptions.contains(_label)
            ? _label
            : AppConstants.LABEL_ALL_LABELS;
    final DateTime now = DateTime.now();
    final List<DueCustomerEntry> visible = index == null
        ? const <DueCustomerEntry>[]
        : index.filter(
            label: effectiveLabel,
            due: _filter,
            now: now,
            keyword: _keyword,
          );

    return Scaffold(
      backgroundColor: _pageBg,
      appBar: AppBar(
        title: const Text('待联系'),
        actions: <Widget>[
          IconButton(
            tooltip: '全选当前列表',
            onPressed: () => _selectAllVisible(visible),
            icon: const Icon(Icons.done_all),
          ),
        ],
      ),
      body: customerState.when(
        data: (_) => indexState.when(
          data: (DueCustomerIndex loadedIndex) => _buildContent(
            index: loadedIndex,
            labelOptions: labelOptions,
            effectiveLabel: effectiveLabel,
            visible: visible,
            now: now,
          ),
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (Object error, StackTrace stack) => Center(
            child: Text('${AppConstants.MSG_LOADING_ERROR}$error'),
          ),
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace stack) =>
            Center(child: Text('${AppConstants.MSG_LOADING_ERROR}$error')),
      ),
      bottomNavigationBar: _buildBottomBar(),
    );
  }

  Widget _buildContent({
    required DueCustomerIndex index,
    required List<String> labelOptions,
    required String effectiveLabel,
    required List<DueCustomerEntry> visible,
    required DateTime now,
  }) {
    return Column(
      children: <Widget>[
        _buildSummary(index.summaryFor(effectiveLabel, now)),
        _buildSearch(),
        _buildTagBar(index, labelOptions, effectiveLabel),
        _buildFilters(),
        Expanded(
          child: visible.isEmpty
              ? _buildEmpty(effectiveLabel)
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                  itemCount: visible.length,
                  itemBuilder: (BuildContext context, int index) =>
                      _buildTile(visible[index], now),
                ),
        ),
      ],
    );
  }

  List<String> _labelOptions(
    DueCustomerIndex index,
    List<String> libraryTags,
  ) =>
      CustomerLabelOptions.build(
        libraryTags: libraryTags,
        usedLabels: index.labels,
      );

  Widget _buildTagBar(
    DueCustomerIndex index,
    List<String> labelOptions,
    String effectiveLabel,
  ) {
    final List<String> shownLabels = <String>[
      for (final String label in labelOptions)
        if (index.countOf(label) > 0 || label == effectiveLabel) label,
    ];
    if (index.total == 0 && shownLabels.isEmpty) {
      return const SizedBox.shrink();
    }
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: <Widget>[
            _buildTagChip(
              AppConstants.LABEL_ALL_LABELS,
              index.total,
              effectiveLabel == AppConstants.LABEL_ALL_LABELS,
            ),
            for (final String label in shownLabels)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: _buildTagChip(
                  label,
                  index.countOf(label),
                  effectiveLabel == label,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTagChip(String label, int count, bool selected) {
    return ChoiceChip(
      label: Text('$label $count'),
      selected: selected,
      visualDensity: VisualDensity.compact,
      onSelected: (_) => _onLabelChanged(label),
    );
  }

  Widget _buildEmpty(String effectiveLabel) {
    final bool filtered = _keyword.isNotEmpty ||
        _filter != DueFilter.all ||
        effectiveLabel != AppConstants.LABEL_ALL_LABELS;
    if (!filtered) {
      return const Center(
        child: Text(
          AppConstants.MSG_NO_TODO_DATA,
          style: TextStyle(color: _textSub),
        ),
      );
    }
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Text(
            effectiveLabel != AppConstants.LABEL_ALL_LABELS
                ? '该标签下暂无待联系客户'
                : '没有符合筛选条件的客户',
            style: const TextStyle(color: _textSub),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _clearFilters,
            child: const Text(AppConstants.LABEL_CLEAR_FILTER),
          ),
        ],
      ),
    );
  }

  Widget _buildSummary(DueSummary summary) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: <Color>[Color(0xFF2C4A9A), Color(0xFF4A78F0)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  '待联系',
                  style: TextStyle(fontSize: 17, color: Colors.white),
                ),
                const SizedBox(height: 4),
                Text(
                  '共 ${summary.total} 位客户',
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFFCFD8F5),
                  ),
                ),
              ],
            ),
          ),
          _summaryNumber('逾期', summary.overdue),
          const SizedBox(width: 20),
          _summaryNumber('今日', summary.today),
          const SizedBox(width: 20),
          _summaryNumber('未来7天', summary.next7),
        ],
      ),
    );
  }

  Widget _summaryNumber(String label, int value) {
    return Column(
      children: <Widget>[
        Text(
          '$value',
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: Color(0xFFCFD8F5)),
        ),
      ],
    );
  }

  Widget _buildSearch() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: TextField(
        controller: _searchController,
        decoration: InputDecoration(
          isDense: true,
          prefixIcon: const Icon(Icons.search, size: 20),
          hintText: AppConstants.HINT_SEARCH_CUSTOMER,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide.none,
          ),
          filled: true,
          fillColor: const Color(0xFFF2F3F5),
        ),
        onChanged: _onSearchChanged,
      ),
    );
  }

  Widget _buildFilters() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: DueFilter.values.map((DueFilter filter) {
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(DueCustomerService.filterLabel(filter)),
                selected: _filter == filter,
                onSelected: (_) => _onFilterChanged(filter),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildTile(DueCustomerEntry entry, DateTime now) {
    return ValueListenableBuilder<Set<int>>(
      valueListenable: _selected,
      builder: (BuildContext context, Set<int> selectedIds, Widget? child) {
        return _buildTileContent(
          entry,
          now,
          selectedIds.contains(entry.customer.id),
        );
      },
    );
  }

  Widget _buildTileContent(
    DueCustomerEntry entry,
    DateTime now,
    bool selected,
  ) {
    final Customer customer = entry.customer;
    final bool overdue =
        DueCustomerService.isOverdueNext(entry.nextContact, now);
    final String name = _displayName(customer);
    final String status =
        DueCustomerService.statusLabelForNext(entry.nextContact, now);
    final String? phone2 = entry.backupPhone;
    final Color statusColor =
        overdue ? _danger : (status == '今天' ? _warning : _accent);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: InkWell(
        onTap: () => _toggle(entry),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 8, 12, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Checkbox(
                value: selected,
                onChanged: (_) => _toggle(entry),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        CustomerTypeBadge(type: entry.type),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: _textMain,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            status,
                            style: TextStyle(fontSize: 12, color: statusColor),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${entry.label} · '
                      '${AppConstants.LABEL_NEXT_CONTACT}：'
                      '${_dateFormat.format(entry.nextContact)}',
                      style: const TextStyle(fontSize: 13, color: _textSub),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      phone2 == null
                          ? '${AppConstants.LABEL_PHONE1}:${customer.phone}'
                          : '${AppConstants.LABEL_PHONE1}:${customer.phone}    '
                              '${AppConstants.LABEL_PHONE2}:$phone2',
                      style: const TextStyle(fontSize: 13, color: _textMain),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomBar() {
    return SafeArea(
      top: false,
      child: ValueListenableBuilder<Set<int>>(
        valueListenable: _selected,
        builder: (BuildContext context, Set<int> selectedIds, Widget? child) {
          return Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
            child: Row(
              children: <Widget>[
                Text(
                  '已选 ${selectedIds.length} 个',
                  style: const TextStyle(fontSize: 14, color: _textMain),
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: selectedIds.isEmpty ? null : _addToTask,
                  icon: const Icon(Icons.playlist_add, size: 18),
                  label: const Text('加入拨号任务'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  String _displayName(Customer customer) {
    final String name = customer.name.trim();
    if (name.isEmpty || name == customer.phone.trim()) {
      return AppConstants.LABEL_EMPTY_VALUE;
    }
    return name;
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    if (value.trim().isEmpty) {
      if (_keyword.isNotEmpty) setState(() => _keyword = '');
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      setState(() => _keyword = value.trim().toLowerCase());
    });
  }

  void _onLabelChanged(String label) {
    if (_label == label) return;
    setState(() => _label = label);
    _clearSelection();
  }

  void _onFilterChanged(DueFilter filter) {
    if (_filter == filter) return;
    setState(() => _filter = filter);
    _clearSelection();
  }

  void _clearFilters() {
    _searchDebounce?.cancel();
    _searchController.clear();
    setState(() {
      _keyword = '';
      _filter = DueFilter.all;
      _label = AppConstants.LABEL_ALL_LABELS;
    });
    _clearSelection();
  }

  void _clearSelection() {
    if (_selected.value.isNotEmpty) _selected.value = <int>{};
  }

  void _toggle(DueCustomerEntry entry) {
    final Set<int> next = Set<int>.of(_selected.value);
    if (!next.add(entry.customer.id)) next.remove(entry.customer.id);
    _selected.value = next;
  }

  void _selectAllVisible(List<DueCustomerEntry> visible) {
    final Set<int> ids =
        visible.map((DueCustomerEntry e) => e.customer.id).toSet();
    final Set<int> next = Set<int>.of(_selected.value);
    if (ids.every(next.contains)) {
      next.removeAll(ids);
    } else {
      next.addAll(ids);
    }
    _selected.value = next;
  }

  Future<void> _addToTask() async {
    final DueCustomerIndex? index =
        ref.read(_dueCustomerIndexProvider).valueOrNull;
    final List<Customer> all = index == null
        ? ref.read(customerListProvider).valueOrNull ?? const <Customer>[]
        : index.all
            .map((DueCustomerEntry e) => e.customer)
            .toList(growable: false);
    final Set<int> selectedIds = _selected.value;
    final List<Customer> selected = all
        .where((Customer e) => selectedIds.contains(e.id))
        .toList(growable: false);
    if (selected.isEmpty) return;
    final List<DuplicatePhoneGroup> duplicateGroups =
        CustomerBatchService.findDuplicateGroups(customers: selected);
    DuplicatePhonePolicy duplicatePolicy = DuplicatePhonePolicy.keepFirst;
    if (duplicateGroups.isNotEmpty) {
      final DuplicatePhonePolicy? choice =
          await showDuplicatePhoneDialog(context, duplicateGroups);
      if (choice == null || !mounted) return;
      duplicatePolicy = choice;
    }
    final DateTime now = DateTime.now();
    try {
      final target = await ref.read(batchProvider.notifier).create(
            name: '待联系 ${DateFormat('MM/dd HH:mm').format(now)}',
            total: 0,
          );
      final BatchAddResult result = CustomerBatchService.build(
        customers: selected,
        batchId: target.id,
        batchName: target.name,
        now: now,
        duplicatePolicy: duplicatePolicy,
      );
      if (result.added == 0) {
        await ref.read(batchProvider.notifier).delete(target.id);
        if (mounted) {
          CommonToast.show(AppConstants.MSG_NO_PHONE_TO_ADD, context: context);
        }
        return;
      }
      await ref
          .read(customerListProvider.notifier)
          .importCustomers(result.records);
      await ref.read(batchProvider.notifier).setTotal(target.id, result.added);
      if (!mounted) return;
      _clearSelection();
      final String skippedText =
          result.skipped > 0 ? '，跳过 ${result.skipped} 个重复号码' : '';
      CommonToast.success(
        '已加入 ${result.added} 个号码$skippedText',
        context: context,
      );
    } catch (error) {
      if (mounted) CommonToast.show('加入失败：$error', context: context);
    }
  }
}
