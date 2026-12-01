import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../viewmodels/CustomerProvider.dart';
import '../../viewmodels/Customer.dart';
import '../../services/NumberMeta.dart';
import '../../components/CustomAppBar.dart';
import '../../components/CustomerTile.dart';
import '../../components/CommonToast.dart';
import '../../constants/AppConstants.dart';

/// 客户管理页面标签状态
final customerTabProvider = StateProvider<int>((ref) => 0);

enum CustomerSortMode {
  name,
  latest,
}

final customerSortProvider = StateProvider<CustomerSortMode>((ref) {
  return CustomerSortMode.name;
});

/// 客户搜索关键词（空字符串表示未搜索）
final customerSearchProvider = StateProvider<String>((ref) => '');

/// 搜索栏是否展开
final customerSearchVisibleProvider = StateProvider<bool>((ref) => false);

/// 筛选面板是否展开
final customerFilterVisibleProvider = StateProvider<bool>((ref) => false);

/// 跟进状态筛选（null = 全部）
final customerFollowFilterProvider = StateProvider<String?>((ref) => null);

/// 客户意愿筛选（null = 全部；否则取 >= N 星）
final customerRatingFilterProvider = StateProvider<int?>((ref) => null);

/// 标签筛选（多选，满足任一；空集合 = 全部）
final customerTagFiltersProvider =
    StateProvider<Set<String>>((ref) => <String>{});

/// 收藏筛选（null = 全部，true = 已收藏，false = 未收藏）
final customerFavFilterProvider = StateProvider<bool?>((ref) => null);

/// 时间筛选：0 全部 / 1 今天 / 2 昨天 / 3 近三天 / 4 近七天 / 5 自定义
final customerTimeFilterProvider = StateProvider<int>((ref) => 0);

/// 自定义时间区间（仅 timeFilter = 5 时生效）
final customerTimeRangeProvider = StateProvider<DateTimeRange?>((ref) => null);

/// 客户管理页面
class CustomerPage extends ConsumerWidget {
  const CustomerPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 监听当前选中的标签 (0: 客户, 1: 待办)
    final selectedTab = ref.watch(customerTabProvider);
    final sortMode = ref.watch(customerSortProvider);
    final customerState = ref.watch(customerListProvider);
    final searchVisible = ref.watch(customerSearchVisibleProvider);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: CustomAppBar(
        title: '', // 标题由 titleWidget 接管
        showLeadingSearch: false, // 隐藏左侧默认搜索
        titleWidget: Row(
          children: [
            _buildTabItem(
                context, ref, AppConstants.LABEL_CUSTOMER, 0, selectedTab),
            const SizedBox(width: 20),
            _buildTabItem(
                context, ref, AppConstants.LABEL_TODO, 1, selectedTab),
          ],
        ),
        actions: [
          AppBarButton(
            icon: searchVisible ? Icons.close : Icons.search,
            label: AppConstants.LABEL_SEARCH,
            onPressed: () => _toggleSearch(ref),
          ),
          AppBarButton(
            icon: Icons.ios_share,
            label: AppConstants.LABEL_EXPORT,
            onPressed: () =>
                _showNotImplemented(context, AppConstants.LABEL_EXPORT),
          ),
          AppBarButton(
            icon: Icons.person_add_alt_1_outlined,
            label: AppConstants.LABEL_ADD,
            onPressed: () => context.push('/customer/add'),
          ),
          AppBarButton(
            icon: Icons.group_add_outlined,
            label: AppConstants.LABEL_BATCH,
            onPressed: () =>
                _showNotImplemented(context, AppConstants.LABEL_BATCH),
          ),
        ],
      ),
      body: selectedTab == 0
          ? _buildCustomerList(
              context, ref, sortMode, customerState, colorScheme)
          : _buildTodoList(context, colorScheme),
    );
  }

  /// 构建标签项
  Widget _buildTabItem(BuildContext context, WidgetRef ref, String label,
      int index, int selectedIndex) {
    final isSelected = index == selectedIndex;
    final theme = Theme.of(context);

    return GestureDetector(
      onTap: () => ref.read(customerTabProvider.notifier).state = index,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 18,
              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              color: isSelected
                  ? theme.colorScheme.onSurface
                  : theme.colorScheme.onSurface.withValues(alpha: 0.5),
            ),
          ),
          if (isSelected)
            Container(
              margin: const EdgeInsets.only(top: 4),
              height: 2,
              width: 20,
              color: theme.colorScheme.primary,
            ),
        ],
      ),
    );
  }

  /// 构建客户列表
  Widget _buildCustomerList(
      BuildContext context,
      WidgetRef ref,
      CustomerSortMode sortMode,
      AsyncValue customerState,
      ColorScheme colorScheme) {
    final String keyword =
        ref.watch(customerSearchProvider).trim().toLowerCase();
    final bool searchVisible = ref.watch(customerSearchVisibleProvider);
    final bool filterVisible = ref.watch(customerFilterVisibleProvider);
    final String? followFilter = ref.watch(customerFollowFilterProvider);
    final int? ratingFilter = ref.watch(customerRatingFilterProvider);
    final Set<String> tagFilters = ref.watch(customerTagFiltersProvider);
    final bool? favFilter = ref.watch(customerFavFilterProvider);
    final int timeFilter = ref.watch(customerTimeFilterProvider);
    final DateTimeRange? timeRange = ref.watch(customerTimeRangeProvider);
    final int activeFilterCount = (followFilter == null ? 0 : 1) +
        (ratingFilter == null ? 0 : 1) +
        (tagFilters.isEmpty ? 0 : 1) +
        (favFilter == null ? 0 : 1) +
        (timeFilter == 0 ? 0 : 1);

    return Column(
      children: [
        if (searchVisible)
          _CustomerSearchBar(
            initialValue: ref.watch(customerSearchProvider),
            onChanged: (String value) =>
                ref.read(customerSearchProvider.notifier).state = value,
          ),
        // 顶部筛选与排序栏
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            children: [
              SegmentedButton<CustomerSortMode>(
                showSelectedIcon: false,
                style: const ButtonStyle(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                  padding: WidgetStatePropertyAll(
                      EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
                ),
                segments: const [
                  ButtonSegment(
                    value: CustomerSortMode.name,
                    label: Text(AppConstants.LABEL_ALL_CUSTOMERS),
                  ),
                  ButtonSegment(
                    value: CustomerSortMode.latest,
                    label: Text(AppConstants.LABEL_LATEST_ADDED),
                  ),
                ],
                selected: {sortMode},
                onSelectionChanged: (selection) {
                  ref.read(customerSortProvider.notifier).state =
                      selection.first;
                },
              ),
              const Spacer(),
              // 筛选按钮
              TextButton.icon(
                onPressed: () {
                  final bool next = !ref.read(customerFilterVisibleProvider);
                  ref.read(customerFilterVisibleProvider.notifier).state =
                      next;
                },
                icon: const Icon(Icons.filter_list, size: 18),
                label: Text(activeFilterCount == 0
                    ? AppConstants.LABEL_FILTER
                    : '${AppConstants.LABEL_FILTER}($activeFilterCount)'),
                style: TextButton.styleFrom(
                  backgroundColor: colorScheme.surfaceContainerHighest,
                  foregroundColor: colorScheme.onSurfaceVariant,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (filterVisible) _buildFilterPanel(context, ref, colorScheme),
        // 客户列表区域
        Expanded(
          child: customerState.when(
            data: (customers) {
              // 客户列表只显示「客户」：拨打后被标记为客户的号码 + 手工添加的老客户；
              // 导入的任务号码不会出现在这里（没有联系，怎么会成为客户）
              final List<Customer> visibleCustomers = customers
                  .whereType<Customer>()
                  .where(NumberMeta.isCustomer)
                  .where((Customer c) => _matchesKeyword(c, keyword))
                  .where((Customer c) =>
                      followFilter == null ||
                      AppConstants.normalizeFollowStatus(c.tag) == followFilter)
                  .where((Customer c) =>
                      ratingFilter == null || c.rating >= ratingFilter)
                  .where((Customer c) =>
                      tagFilters.isEmpty ||
                      NumberMeta.tagsOf(c).any(tagFilters.contains))
                  .where((Customer c) =>
                      favFilter == null ||
                      NumberMeta.isFavorite(c) == favFilter)
                  .where((Customer c) =>
                      _matchTimeFilter(c.createdAt, timeFilter, timeRange))
                  .toList();
              final sortedCustomers = [...visibleCustomers];
              if (sortMode == CustomerSortMode.latest) {
                sortedCustomers
                    .sort((a, b) => b.createdAt.compareTo(a.createdAt));
              } else {
                sortedCustomers.sort((a, b) {
                  final an = a.name.trim().toLowerCase();
                  final bn = b.name.trim().toLowerCase();
                  return an.compareTo(bn);
                });
              }

              if (sortedCustomers.isEmpty) {
                final bool filtered =
                    keyword.isNotEmpty || activeFilterCount > 0;
                return Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Text(
                        filtered
                            ? AppConstants.MSG_NO_SEARCH_RESULT
                            : AppConstants.MSG_NO_CUSTOMER_DATA,
                        style: TextStyle(
                            color:
                                colorScheme.onSurface.withValues(alpha: 0.5)),
                      ),
                      if (filtered) ...<Widget>[
                        const SizedBox(height: 12),
                        TextButton(
                          onPressed: () {
                            ref.read(customerSearchProvider.notifier).state =
                                '';
                            ref
                                .read(customerSearchVisibleProvider.notifier)
                                .state = false;
                            _resetFilters(ref);
                          },
                          child: const Text(AppConstants.LABEL_CLEAR_FILTER),
                        ),
                      ],
                    ],
                  ),
                );
              }
              return ListView.builder(
                padding: const EdgeInsets.only(bottom: 8),
                itemCount: sortedCustomers.length,
                itemBuilder: (context, index) {
                  final customer = sortedCustomers[index] as Customer;
                  return CustomerTile(
                    customer: customer,
                    onTap: () {
                      context.push('/customer/edit', extra: customer);
                    },
                    onLongPress: () {
                      _showCustomerActions(context, ref, customer);
                    },
                  );
                },
              );
            },
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, stack) =>
                Center(child: Text('${AppConstants.MSG_LOADING_ERROR}$err')),
          ),
        ),
      ],
    );
  }

  /// 构建待办列表 (占位)
  Widget _buildTodoList(BuildContext context, ColorScheme colorScheme) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.checklist_rtl,
            size: 80,
            color: colorScheme.onSurface.withValues(alpha: 0.1),
          ),
          const SizedBox(height: 16),
          Text(
            AppConstants.MSG_NO_TODO_DATA,
            style:
                TextStyle(color: colorScheme.onSurface.withValues(alpha: 0.4)),
          ),
        ],
      ),
    );
  }

  /// 展开/收起搜索栏；收起时清空关键词
  void _toggleSearch(WidgetRef ref) {
    final bool next = !ref.read(customerSearchVisibleProvider);
    ref.read(customerSearchVisibleProvider.notifier).state = next;
    if (!next) ref.read(customerSearchProvider.notifier).state = '';
  }

  /// 重置所有筛选条件
  void _resetFilters(WidgetRef ref) {
    ref.read(customerFollowFilterProvider.notifier).state = null;
    ref.read(customerRatingFilterProvider.notifier).state = null;
    ref.read(customerTagFiltersProvider.notifier).state = <String>{};
    ref.read(customerFavFilterProvider.notifier).state = null;
    ref.read(customerTimeFilterProvider.notifier).state = 0;
    ref.read(customerTimeRangeProvider.notifier).state = null;
  }

  /// 时间筛选匹配：按本地日界计算，避免「最近 24 小时」跨天歧义
  bool _matchTimeFilter(DateTime createdAt, int mode, DateTimeRange? range) {
    if (mode == 0) return true;
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final DateTime tomorrow = today.add(const Duration(days: 1));
    switch (mode) {
      case 1:
        return !createdAt.isBefore(today) && createdAt.isBefore(tomorrow);
      case 2:
        final DateTime yesterday = today.subtract(const Duration(days: 1));
        return !createdAt.isBefore(yesterday) && createdAt.isBefore(today);
      case 3:
        return !createdAt.isBefore(today.subtract(const Duration(days: 2)));
      case 4:
        return !createdAt.isBefore(today.subtract(const Duration(days: 6)));
      case 5:
        if (range == null) return true;
        final DateTime from =
            DateTime(range.start.year, range.start.month, range.start.day);
        final DateTime to =
            DateTime(range.end.year, range.end.month, range.end.day)
                .add(const Duration(days: 1));
        return !createdAt.isBefore(from) && createdAt.isBefore(to);
      default:
        return true;
    }
  }

  Widget _filterChip(String label, bool selected, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        visualDensity: VisualDensity.compact,
        onSelected: (_) => onTap(),
      ),
    );
  }

  Widget _horizontalChips(List<Widget> children) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: children),
    );
  }

  /// 内联筛选面板：跟进状态 / 客户意愿 / 标签 / 收藏 / 时间
  Widget _buildFilterPanel(
      BuildContext context, WidgetRef ref, ColorScheme colorScheme) {
    final String? follow = ref.watch(customerFollowFilterProvider);
    final int? rating = ref.watch(customerRatingFilterProvider);
    final Set<String> selectedTags = ref.watch(customerTagFiltersProvider);
    final bool? fav = ref.watch(customerFavFilterProvider);
    final int time = ref.watch(customerTimeFilterProvider);
    final DateTimeRange? range = ref.watch(customerTimeRangeProvider);

    // 标签候选：预设 5 个 + 现有客户数据里出现过的自定义标签
    final List<Customer> allCustomers =
        ref.watch(customerListProvider).valueOrNull ?? <Customer>[];
    final Set<String> dynamicTags = <String>{};
    for (final Customer c in allCustomers) {
      dynamicTags.addAll(NumberMeta.tagsOf(c));
    }
    final List<String> extraTags = dynamicTags
        .where((String t) => !AppConstants.PRESET_TAGS.contains(t))
        .toList()
      ..sort();

    const List<String> timeLabels = <String>[
      '全部',
      '今天',
      '昨天',
      '近三天',
      '近七天',
      '自定义',
    ];

    return Container(
      width: double.infinity,
      color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _horizontalChips(<Widget>[
            _filterChip('全部', follow == null, () {
              ref.read(customerFollowFilterProvider.notifier).state = null;
            }),
            ...AppConstants.FOLLOW_STATUS_OPTIONS.map(
              (String s) => _filterChip(s, follow == s, () {
                ref.read(customerFollowFilterProvider.notifier).state = s;
              }),
            ),
          ]),
          _horizontalChips(<Widget>[
            _filterChip('全部', rating == null, () {
              ref.read(customerRatingFilterProvider.notifier).state = null;
            }),
            ...List<int>.generate(5, (int i) => i + 1).map(
              (int star) => _filterChip('≥$star星', rating == star, () {
                ref.read(customerRatingFilterProvider.notifier).state = star;
              }),
            ),
          ]),
          _horizontalChips(<Widget>[
            _filterChip('全部', selectedTags.isEmpty, () {
              ref.read(customerTagFiltersProvider.notifier).state = <String>{};
            }),
            ...<String>[...AppConstants.PRESET_TAGS, ...extraTags]
                .map((String tag) {
              final bool on = selectedTags.contains(tag);
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilterChip(
                  label: Text(tag),
                  selected: on,
                  visualDensity: VisualDensity.compact,
                  onSelected: (bool value) {
                    final Set<String> next = <String>{...selectedTags};
                    if (value) {
                      next.add(tag);
                    } else {
                      next.remove(tag);
                    }
                    ref.read(customerTagFiltersProvider.notifier).state = next;
                  },
                ),
              );
            }),
          ]),
          _horizontalChips(<Widget>[
            _filterChip('全部', fav == null, () {
              ref.read(customerFavFilterProvider.notifier).state = null;
            }),
            _filterChip('已收藏', fav == true, () {
              ref.read(customerFavFilterProvider.notifier).state = true;
            }),
            _filterChip('未收藏', fav == false, () {
              ref.read(customerFavFilterProvider.notifier).state = false;
            }),
          ]),
          _horizontalChips(<Widget>[
            ...List<Widget>.generate(timeLabels.length, (int i) {
              final String label = (i == 5 && range != null)
                  ? '${DateFormat('MM-dd').format(range.start)}~${DateFormat('MM-dd').format(range.end)}'
                  : timeLabels[i];
              return _filterChip(label, time == i, () async {
                if (i != 5) {
                  ref.read(customerTimeFilterProvider.notifier).state = i;
                  return;
                }
                final DateTime now = DateTime.now();
                final DateTimeRange? picked = await showDateRangePicker(
                  context: context,
                  firstDate: DateTime(now.year - 3),
                  lastDate: DateTime(now.year + 1),
                  initialDateRange: range,
                );
                if (picked == null) return;
                ref.read(customerTimeRangeProvider.notifier).state = picked;
                ref.read(customerTimeFilterProvider.notifier).state = 5;
              });
            }),
          ]),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _resetFilters(ref),
                  child: const Text('重置'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: () => ref
                      .read(customerFilterVisibleProvider.notifier)
                      .state = false,
                  child: const Text(AppConstants.BTN_CONFIRM),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showNotImplemented(BuildContext context, String label) {
    CommonToast.show('$label ${AppConstants.MSG_NOT_IMPLEMENTED}',
        context: context);
  }

  Future<void> _showCustomerActions(
      BuildContext context, WidgetRef ref, Customer customer) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.call_outlined),
                title: const Text('拨打'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _dialCustomer(context, customer);
                },
              ),
              ListTile(
                leading: const Icon(Icons.visibility_outlined),
                title: const Text('查看'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _showCustomerDetails(context, customer);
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
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (dialogContext) {
                      return AlertDialog(
                        title: const Text('删除客户'),
                        content: Text('确定删除“${customer.name}”吗？'),
                        actions: [
                          TextButton(
                            onPressed: () =>
                                Navigator.of(dialogContext).pop(false),
                            child: const Text(AppConstants.BTN_CANCEL),
                          ),
                          TextButton(
                            onPressed: () =>
                                Navigator.of(dialogContext).pop(true),
                            child: const Text('删除'),
                          ),
                        ],
                      );
                    },
                  );
                  if (confirmed != true) return;
                  await ref
                      .read(customerListProvider.notifier)
                      .deleteCustomer(customer.id);
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  Future<void> _dialCustomer(BuildContext context, Customer customer) async {
    final phone = customer.phone.trim();
    final uri = Uri(scheme: 'tel', path: phone);
    final ok = await canLaunchUrl(uri);
    if (!ok) {
      if (!context.mounted) return;
      CommonToast.show('当前平台不支持拨打该号码', context: context);
      return;
    }
    await launchUrl(uri);
  }

  Future<void> _showCustomerDetails(
      BuildContext context, Customer customer) async {
    String? backupPhone;
    String? remark;
    List<String> industries = const [];

    final note = customer.note;
    if (note != null && note.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(note);
        if (decoded is Map) {
          final bp = decoded['backupPhone'];
          final rm = decoded['remark'];
          final inds = decoded['industries'];
          if (bp is String && bp.trim().isNotEmpty) backupPhone = bp.trim();
          if (rm is String && rm.trim().isNotEmpty) remark = rm.trim();
          if (inds is List) {
            industries = inds
                .whereType<String>()
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList();
          }
        }
      } catch (_) {}
    }

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final createdAt =
            DateFormat('yyyy-MM-dd HH:mm').format(customer.createdAt);
        return AlertDialog(
          title: Text(customer.name),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('电话：${customer.phone}'),
              if (backupPhone != null) Text('备用：$backupPhone'),
              Text('状态：${customer.tag}  意愿：${customer.rating}星'),
              Text('添加时间：$createdAt'),
              if (industries.isNotEmpty) Text('行业：${industries.join('、')}'),
              if (remark != null) Text('备注：$remark'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text(AppConstants.BTN_CONFIRM),
            ),
          ],
        );
      },
    );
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
