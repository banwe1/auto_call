import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../components/CommonToast.dart';
import '../../components/CustomerTypeBadge.dart';
import '../../components/DuplicatePhoneDialog.dart';
import '../../constants/AppConstants.dart';
import '../../services/CustomerBatchService.dart';
import '../../services/DueCustomerService.dart';
import '../../services/NumberMeta.dart';
import '../../viewmodels/BatchProvider.dart';
import '../../viewmodels/Customer.dart';
import '../../viewmodels/CustomerProvider.dart';

const Color _accent = Color(0xFF3D7CF6);
const Color _textMain = Color(0xFF333333);
const Color _textSub = Color(0xFF999999);
const Color _pageBg = Color(0xFFF5F6F8);
const Color _danger = Color(0xFFE05B4D);
const Color _warning = Color(0xFFF59A23);

class TodoPage extends ConsumerStatefulWidget {
  const TodoPage({super.key});

  @override
  ConsumerState<TodoPage> createState() => _TodoPageState();
}

class _TodoPageState extends ConsumerState<TodoPage> {
  DueFilter _filter = DueFilter.all;
  final Set<int> _selected = <int>{};
  final TextEditingController _searchController = TextEditingController();
  String _keyword = '';
  static final DateFormat _dateFormat = DateFormat('yyyy/MM/dd HH:mm');

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<Customer>> async = ref.watch(customerListProvider);
    final DateTime now = DateTime.now();
    return Scaffold(
      backgroundColor: _pageBg,
      appBar: AppBar(
        title: const Text('待联系'),
        actions: <Widget>[
          IconButton(
            tooltip: '全选当前列表',
            onPressed: () =>
                _selectAllVisible(async.valueOrNull ?? const <Customer>[]),
            icon: const Icon(Icons.done_all),
          ),
        ],
      ),
      body: async.when(
        data: (List<Customer> customers) {
          final DueSummary summary = DueCustomerService.summary(customers, now);
          final List<Customer> visible = DueCustomerService.filter(
            customers,
            filter: _filter,
            now: now,
            keyword: _keyword,
          );
          return Column(
            children: <Widget>[
              _buildSummary(summary),
              _buildSearch(),
              _buildFilters(),
              Expanded(
                child: visible.isEmpty
                    ? const Center(
                        child: Text(
                          AppConstants.MSG_NO_TODO_DATA,
                          style: TextStyle(color: _textSub),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                        itemCount: visible.length,
                        itemBuilder: (BuildContext context, int index) =>
                            _buildTile(visible[index], now),
                      ),
              ),
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace stack) =>
            Center(child: Text('${AppConstants.MSG_LOADING_ERROR}$error')),
      ),
      bottomNavigationBar: _buildBottomBar(),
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
        onChanged: (String value) => setState(() => _keyword = value),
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
                onSelected: (_) => setState(() => _filter = filter),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildTile(Customer customer, DateTime now) {
    final bool selected = _selected.contains(customer.id);
    final bool overdue = DueCustomerService.isOverdue(customer, now);
    final DateTime next = NumberMeta.nextContactOf(customer);
    final String? phone2 = NumberMeta.backupPhoneOf(customer);
    final String name = _displayName(customer);
    final String status = DueCustomerService.statusLabel(customer, now);
    final Color statusColor =
        overdue ? _danger : (status == '今天' ? _warning : _accent);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: InkWell(
        onTap: () => _toggle(customer),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 8, 12, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Checkbox(
                value: selected,
                onChanged: (_) => _toggle(customer),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        CustomerTypeBadge(type: NumberMeta.typeOf(customer)),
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
                      '${NumberMeta.labelOf(customer)} · '
                      '${AppConstants.LABEL_NEXT_CONTACT}：'
                      '${_dateFormat.format(next)}',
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
      child: Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
        child: Row(
          children: <Widget>[
            Text(
              '已选 ${_selected.length} 个',
              style: const TextStyle(fontSize: 14, color: _textMain),
            ),
            const Spacer(),
            FilledButton.icon(
              onPressed: _selected.isEmpty ? null : _addToTask,
              icon: const Icon(Icons.playlist_add, size: 18),
              label: const Text('加入拨号任务'),
            ),
          ],
        ),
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

  void _toggle(Customer customer) {
    setState(() {
      if (!_selected.add(customer.id)) {
        _selected.remove(customer.id);
      }
    });
  }

  void _selectAllVisible(List<Customer> customers) {
    final List<Customer> visible = DueCustomerService.filter(
      customers,
      filter: _filter,
      now: DateTime.now(),
      keyword: _keyword,
    );
    setState(() {
      if (visible.every((Customer e) => _selected.contains(e.id))) {
        _selected.removeAll(visible.map((Customer e) => e.id));
      } else {
        _selected.addAll(visible.map((Customer e) => e.id));
      }
    });
  }

  Future<void> _addToTask() async {
    final List<Customer> all =
        ref.read(customerListProvider).valueOrNull ?? const <Customer>[];
    final List<Customer> selected = all
        .where((Customer e) => _selected.contains(e.id))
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
      setState(() => _selected.clear());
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
