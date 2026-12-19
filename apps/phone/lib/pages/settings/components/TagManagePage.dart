import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../components/CommonToast.dart';
import '../../../components/CustomAppBar.dart';
import '../../../components/TagText.dart';
import '../../../constants/AppConstants.dart';
import '../../../services/NumberMeta.dart';
import '../../../services/TagLibrary.dart';
import '../../../stores/StorageService.dart';
import '../../../viewmodels/Customer.dart';
import '../../../viewmodels/CustomerProvider.dart';
import '../../../viewmodels/TagProvider.dart';

/// 标签管理：维护自定义标签（预设标签只读）。
///
/// 删除自定义标签时会同步清理客户身上已使用的该标签。
class TagManagePage extends ConsumerStatefulWidget {
  const TagManagePage({super.key});

  @override
  ConsumerState<TagManagePage> createState() => _TagManagePageState();
}

class _TagManagePageState extends ConsumerState<TagManagePage> {
  List<String> _custom = <String>[];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final List<String> values = await TagLibrary.load();
    if (!mounted) return;
    setState(() {
      _custom = values;
      _loading = false;
    });
  }

  Future<void> _add() async {
    final TextEditingController controller = TextEditingController();
    final String? input = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text(AppConstants.LABEL_TAG),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: AppConstants.MAX_TAG_LENGTH,
          decoration:
              const InputDecoration(hintText: AppConstants.HINT_INPUT_TAG),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text(AppConstants.BTN_CANCEL),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text(AppConstants.BTN_CONFIRM),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || input == null) return;
    final String? error = await TagLibrary.add(input);
    if (!mounted) return;
    if (error != null) {
      CommonToast.show(error, context: context);
      return;
    }
    ref.invalidate(tagLibraryProvider);
    await _load();
    if (!mounted) return;
    CommonToast.success('已添加标签：$input', context: context);
  }

  Future<void> _remove(String tag) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('删除标签'),
        content: Text('删除「$tag」后，已使用该标签的客户也会被移除该标签。确定删除吗？'),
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
    if (confirmed != true || !mounted) return;

    final bool removed = await TagLibrary.remove(tag);
    if (!removed) return;

    // 客户标签为单选：删除标签后，使用该标签的客户统一回到默认标签「客户」
    final StorageService storage = ref.read(storageServiceProvider);
    final List<Customer> all = await storage.getAllCustomers();
    final List<Customer> changed = <Customer>[];
    for (final Customer customer in all) {
      if (NumberMeta.labelOf(customer) == tag || customer.tag.trim() == tag) {
        NumberMeta.setLabel(customer, AppConstants.DEFAULT_LABEL);
        changed.add(customer);
      }
    }
    if (changed.isNotEmpty) {
      await storage.updateCustomers(changed);
    }
    ref.invalidate(tagLibraryProvider);
    ref.invalidate(customerListProvider);
    await _load();
    if (!mounted) return;
    CommonToast.success('已删除标签：$tag（${changed.length} 个客户已改为「客户」）',
        context: context);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: CustomAppBar(
        title: AppConstants.LABEL_TAG_MANAGE,
        showDefaultActions: false,
        actions: <AppBarButton>[
          AppBarButton(
            icon: Icons.add,
            label: AppConstants.LABEL_ADD,
            onPressed: _add,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
              children: <Widget>[
                _sectionTitle('预设标签（不可删除）'),
                Wrap(
                  children: <String>[
                    AppConstants.DEFAULT_LABEL,
                    ...AppConstants.PRESET_TAGS,
                  ].map((String tag) => TagText(label: tag)).toList(),
                ),
                const SizedBox(height: 20),
                _sectionTitle('自定义标签'),
                if (_custom.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      '还没有自定义标签，点右上角「+」添加',
                      style: TextStyle(
                        fontSize: 13,
                        color: colorScheme.onSurface.withValues(alpha: 0.45),
                      ),
                    ),
                  )
                else
                  Wrap(
                    children: _custom
                        .map(
                          (String tag) => TagText(
                            label: tag,
                            onDelete: () => _remove(tag),
                          ),
                        )
                        .toList(),
                  ),
              ],
            ),
    );
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          color: Colors.black.withValues(alpha: 0.5),
        ),
      ),
    );
  }
}
