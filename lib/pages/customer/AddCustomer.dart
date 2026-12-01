import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../constants/AppConstants.dart';
import '../../services/NumberMeta.dart';
import '../../viewmodels/Customer.dart';
import '../../viewmodels/CustomerProvider.dart';
import '../../components/CommonToast.dart';

class AddCustomerPage extends ConsumerStatefulWidget {
  final Customer? initialCustomer;

  /// 新建客户时预填的电话号码（如从任务详情「标记客户」进入）
  final String? initialPhone;

  const AddCustomerPage({super.key, this.initialCustomer, this.initialPhone});

  @override
  ConsumerState<AddCustomerPage> createState() => _AddCustomerPageState();
}

class _AddCustomerPageState extends ConsumerState<AddCustomerPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _remarkController = TextEditingController();

  String _followStatus = '初访';
  int _intentionStars = 1;
  String? _backupPhone;
  /// 客户标签（预设 + 自定义）
  final List<String> _tags = <String>[];

  @override
  void initState() {
    super.initState();
    final customer = widget.initialCustomer;
    if (customer == null) {
      final String? phone = widget.initialPhone;
      if (phone != null && phone.trim().isNotEmpty) {
        _phoneController.text = phone.trim();
      }
      return;
    }

    _nameController.text = customer.name;
    _phoneController.text = customer.phone;
    _followStatus = customer.tag;
    _intentionStars = customer.rating;

    final note = customer.note;
    if (note == null || note.trim().isEmpty) return;
    try {
      final decoded = jsonDecode(note);
      if (decoded is! Map) return;
      final backupPhone = decoded['backupPhone'];
      final remark = decoded['remark'];

      if (backupPhone is String && backupPhone.trim().isNotEmpty) {
        _backupPhone = backupPhone.trim();
      }
      if (remark is String && remark.trim().isNotEmpty) {
        _remarkController.text = remark.trim();
      }
      // 兼容旧数据：tags 为空时回退读取 industries
      _tags
        ..clear()
        ..addAll(NumberMeta.tagsOf(customer));
    } catch (_) {}
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _remarkController.dispose();
    super.dispose();
  }

  String? _validatePhone(String? value) {
    final phone = (value ?? '').trim();
    if (phone.isEmpty) return '请输入电话号码';
    final phoneRegExp = RegExp(r'^\+?\d{6,20}$');
    if (!phoneRegExp.hasMatch(phone)) return '请输入正确的电话号码';
    return null;
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final name = _nameController.text.trim();
    final phone = _phoneController.text.trim();
    final remark = _remarkController.text.trim();

    // 保留 note 里已有的键（批次归属、拨号状态、情况标记等），只更新客户资料
    final existing = widget.initialCustomer;
    final Map<String, dynamic> extra = existing == null
        ? <String, dynamic>{}
        : NumberMeta.raw(existing);
    extra['backupPhone'] = _backupPhone;
    extra['remark'] = remark.isEmpty ? null : remark;
    extra['tags'] = _tags.isEmpty ? null : List<String>.from(_tags);
    extra.remove('industries');

    final customer = Customer()
      ..name = name.isEmpty ? phone : name
      ..phone = phone
      ..tag = _followStatus
      ..rating = _intentionStars
      ..createdAt = existing?.createdAt ?? DateTime.now()
      ..note = jsonEncode(extra);
    if (existing != null) {
      customer.id = existing.id;
    }

    await ref.read(customerListProvider.notifier).saveCustomer(customer);
    if (!mounted) return;
    context.pop();
  }

  Future<void> _editBackupPhone() async {
    final controller = TextEditingController(text: _backupPhone ?? '');
    final result = await showDialog<String?>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('备用号码'),
          content: TextField(
            controller: controller,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(hintText: '请输入备用号码'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(null),
              child: const Text(AppConstants.BTN_CANCEL),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.of(context).pop(controller.text.trim()),
              child: const Text(AppConstants.BTN_CONFIRM),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (!mounted) return;
    setState(() {
      _backupPhone = (result == null || result.isEmpty) ? null : result;
    });
  }

  Future<void> _selectFollowStatus() async {
    final options = ['初访', '跟进中', '有意向', '已成交', '无效'];
    final selected = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: options
              .map(
                (e) => ListTile(
                  title: Text(e),
                  trailing: e == _followStatus ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.of(context).pop(e),
                ),
              )
              .toList(),
        ),
      ),
    );
    if (!mounted) return;
    if (selected == null) return;
    setState(() {
      _followStatus = selected;
    });
  }

  Future<void> _selectIntentionStars() async {
    final options = [1, 2, 3, 4, 5];
    final selected = await showModalBottomSheet<int>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: options
              .map(
                (e) => ListTile(
                  title: Text('$e星'),
                  trailing:
                      e == _intentionStars ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.of(context).pop(e),
                ),
              )
              .toList(),
        ),
      ),
    );
    if (!mounted) return;
    if (selected == null) return;
    setState(() {
      _intentionStars = selected;
    });
  }

  /// 自定义标签（不在预设列表中的）
  List<String> get _customTags => _tags
      .where((String tag) => !AppConstants.PRESET_TAGS.contains(tag))
      .toList();

  /// 勾选 / 取消预设标签
  void _toggleTag(String tag, bool selected) {
    setState(() {
      if (selected) {
        if (_tags.contains(tag)) return;
        if (_tags.length >= AppConstants.MAX_TAGS_PER_CUSTOMER) {
          CommonToast.show(AppConstants.MSG_TAG_LIMIT_REACHED,
              context: context);
          return;
        }
        _tags.add(tag);
      } else {
        _tags.remove(tag);
      }
    });
  }

  /// 新增自定义标签（单个输入框）
  Future<void> _addTag() async {
    if (_tags.length >= AppConstants.MAX_TAGS_PER_CUSTOMER) {
      CommonToast.show(AppConstants.MSG_TAG_LIMIT_REACHED, context: context);
      return;
    }
    final controller = TextEditingController();
    final result = await showDialog<String?>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(AppConstants.LABEL_TAG),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLength: AppConstants.MAX_TAG_LENGTH,
            decoration: const InputDecoration(
              hintText: AppConstants.HINT_INPUT_TAG,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(null),
              child: const Text(AppConstants.BTN_CANCEL),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.of(context).pop(controller.text.trim()),
              child: const Text(AppConstants.BTN_CONFIRM),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (!mounted) return;
    final String? value = result?.trim();
    if (value == null || value.isEmpty) return;
    if (_tags.contains(value)) {
      CommonToast.show(AppConstants.MSG_TAG_EXISTS, context: context);
      return;
    }
    setState(() => _tags.add(value));
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppConstants.PADDING, 18, AppConstants.PADDING, 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          text,
          style: TextStyle(
            color: Colors.black.withValues(alpha: 0.55),
            fontSize: 12,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.initialCustomer != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(isEditing ? '编辑客户' : '添加客户'),
        actions: [
          TextButton(
            onPressed: _submit,
            child: Text(isEditing ? '保存' : '确认'),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: ListView(
          children: [
            _sectionTitle('基本信息'),
            _inputRow(
              label: '姓名',
              controller: _nameController,
              hintText: '请输入姓名',
            ),
            _inputRow(
              label: '电话*',
              controller: _phoneController,
              hintText: '请输入电话号码',
              keyboardType: TextInputType.phone,
              validator: _validatePhone,
            ),
            _actionRow(
              label: '备用号码',
              value: _backupPhone ?? '',
              placeholder: ' ',
              onTap: _editBackupPhone,
            ),
            _multilineRow(
              label: '备注',
              controller: _remarkController,
              hintText: '请输入备注',
            ),
            _sectionTitle('跟进信息'),
            _actionRow(
              label: '跟进状态',
              value: _followStatus,
              onTap: _selectFollowStatus,
            ),
            _actionRow(
              label: '客户意愿',
              value: '$_intentionStars星',
              onTap: _selectIntentionStars,
            ),
            _sectionTitle(AppConstants.LABEL_TAGS),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          '${_tags.length}/${AppConstants.MAX_TAGS_PER_CUSTOMER}',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.black.withValues(alpha: 0.45),
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed:
                            _tags.length >= AppConstants.MAX_TAGS_PER_CUSTOMER
                                ? null
                                : _addTag,
                        icon: const Icon(Icons.add_circle_outline, size: 18),
                        label: const Text('新增'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      ...AppConstants.PRESET_TAGS.map(
                        (String tag) => FilterChip(
                          label: Text(tag),
                          selected: _tags.contains(tag),
                          onSelected: (bool value) => _toggleTag(tag, value),
                        ),
                      ),
                      ..._customTags.map(
                        (String tag) => InputChip(
                          label: Text(tag),
                          onDeleted: () => setState(() => _tags.remove(tag)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _divider() => const Divider(height: 1);

  Widget _inputRow({
    required String label,
    required TextEditingController controller,
    required String hintText,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
  }) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: Text(label),
              ),
              Expanded(
                flex: 5,
                child: TextFormField(
                  controller: controller,
                  keyboardType: keyboardType,
                  textAlign: TextAlign.right,
                  validator: validator,
                  decoration: InputDecoration(
                    hintText: hintText,
                    border: InputBorder.none,
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
        ),
        _divider(),
      ],
    );
  }

  Widget _multilineRow({
    required String label,
    required TextEditingController controller,
    required String hintText,
  }) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label),
              const SizedBox(height: 6),
              TextFormField(
                controller: controller,
                maxLines: 3,
                decoration: InputDecoration(
                  hintText: hintText,
                  border: InputBorder.none,
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        _divider(),
      ],
    );
  }

  Widget _actionRow({
    required String label,
    required String value,
    String? placeholder,
    required VoidCallback onTap,
  }) {
    return Column(
      children: [
        ListTile(
          title: Text(label),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                value.isEmpty ? (placeholder ?? '') : value,
                style: TextStyle(
                  color: value.isEmpty
                      ? Colors.black.withValues(alpha: 0.35)
                      : Colors.black.withValues(alpha: 0.7),
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.chevron_right,
                  color: Colors.black.withValues(alpha: 0.35)),
            ],
          ),
          onTap: onTap,
        ),
        _divider(),
      ],
    );
  }
}
