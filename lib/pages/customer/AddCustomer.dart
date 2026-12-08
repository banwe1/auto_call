import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../components/CustomerTypeBadge.dart';
import '../../components/TagText.dart';
import '../../constants/AppConstants.dart';
import '../../services/NumberMeta.dart';
import '../../services/TagLibrary.dart';
import '../../viewmodels/Customer.dart';
import '../../viewmodels/CustomerProvider.dart';

/// 表单行 label 的统一字号
const TextStyle _labelStyle =
    TextStyle(fontSize: 16, color: AppColors.TEXT_PRIMARY);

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
  final _phone1Controller = TextEditingController();
  final _phone2Controller = TextEditingController();
  final _plotController = TextEditingController();
  final _roomController = TextEditingController();
  final _areaController = TextEditingController();
  final _remarkController = TextEditingController();
  final _intervalController = TextEditingController();

  String _sex = AppConstants.SEX_UNKNOWN;
  String _type = AppConstants.DEFAULT_CUSTOMER_TYPE;
  String _label = AppConstants.DEFAULT_LABEL;
  DateTime _contactAt = DateTime.now();
  int _interval = AppConstants.DEFAULT_INTERVAL_DAYS;

  /// 可选标签（客户 + 预设 + 自定义 + 当前客户已有）
  List<String> _labels = <String>[
    AppConstants.DEFAULT_LABEL,
    ...AppConstants.PRESET_TAGS,
  ];

  static final DateFormat _dateTimeFormat =
      DateFormat(AppConstants.DATE_FORMAT_DATE_TIME);

  @override
  void initState() {
    super.initState();
    _loadLabels();
    final Customer? customer = widget.initialCustomer;
    if (customer == null) {
      final String? phone = widget.initialPhone;
      if (phone != null && phone.trim().isNotEmpty) {
        _phone1Controller.text = phone.trim();
      }
      _contactAt = DateTime.now();
      _interval = AppConstants.DEFAULT_INTERVAL_DAYS;
      _intervalController.text = '$_interval';
      return;
    }
    _fillFrom(customer);
  }

  void _fillFrom(Customer customer) {
    final String rawName = customer.name.trim();
    final String phone = customer.phone.trim();
    if (rawName.isNotEmpty && rawName != phone) {
      _nameController.text = rawName;
    }
    _phone1Controller.text = customer.phone;
    _phone2Controller.text = NumberMeta.backupPhoneOf(customer) ?? '';
    _plotController.text = NumberMeta.plotOf(customer);
    _roomController.text = NumberMeta.roomOf(customer);
    _areaController.text = NumberMeta.areaOf(customer);
    _remarkController.text = NumberMeta.remarkOf(customer) ?? '';
    _sex = NumberMeta.sexOf(customer);
    _type = NumberMeta.typeOf(customer);
    _label = NumberMeta.labelOf(customer);

    final DateTime? contactAt = NumberMeta.contactAtOf(customer);
    _contactAt = contactAt ?? NumberMeta.dialedAtOf(customer) ?? DateTime.now();
    // 拨号界面新增的客户（无 contactAt）默认间隔 30 天；导入的客户保留其间隔
    _interval = contactAt == null
        ? AppConstants.DEFAULT_INTERVAL_DAYS
        : NumberMeta.intervalDaysOf(customer);
    _intervalController.text = '$_interval';
  }

  /// 候选标签 = 客户 + 标签库（预设 + 自定义）+ 当前客户已有标签
  Future<void> _loadLabels() async {
    final List<String> library = await TagLibrary.loadAll();
    if (!mounted) return;
    setState(() {
      final Set<String> merged = <String>{
        AppConstants.DEFAULT_LABEL,
        ...library,
        _label,
      };
      _labels = merged.toList();
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phone1Controller.dispose();
    _phone2Controller.dispose();
    _plotController.dispose();
    _roomController.dispose();
    _areaController.dispose();
    _remarkController.dispose();
    _intervalController.dispose();
    super.dispose();
  }

  String? _validateName(String? value) {
    if ((value ?? '').trim().isEmpty) return '请输入姓名';
    return null;
  }

  String? _validatePhone(String? value) {
    final String phone = (value ?? '').trim();
    if (phone.isEmpty) return '请输入电话号码';
    if (!RegExp(r'^\+?\d{6,20}$').hasMatch(phone)) return '请输入正确的电话号码';
    return null;
  }

  String? _validateOptionalPhone(String? value) {
    final String phone = (value ?? '').trim();
    if (phone.isEmpty) return null;
    if (!RegExp(r'^\+?\d{6,20}$').hasMatch(phone)) return '请输入正确的电话号码';
    return null;
  }

  String? _validateInterval(String? value) {
    final String text = (value ?? '').trim();
    if (text.isEmpty) return null;
    final int? days = int.tryParse(text);
    if (days == null || days < 0) return '请输入非负整数';
    return null;
  }

  DateTime get _nextContact => _contactAt.add(
        Duration(days: int.tryParse(_intervalController.text.trim()) ?? 0),
      );

  String get _sexLabel {
    switch (_sex) {
      case AppConstants.SEX_MALE:
        return AppConstants.SEX_MALE_LABEL;
      case AppConstants.SEX_FEMALE:
        return AppConstants.SEX_FEMALE_LABEL;
      default:
        return AppConstants.SEX_UNKNOWN_LABEL;
    }
  }

  Future<void> _selectSex() async {
    const List<String> options = <String>[
      AppConstants.SEX_MALE,
      AppConstants.SEX_FEMALE,
      AppConstants.SEX_UNKNOWN,
    ];
    const Map<String, String> labels = <String, String>{
      AppConstants.SEX_MALE: AppConstants.SEX_MALE_LABEL,
      AppConstants.SEX_FEMALE: AppConstants.SEX_FEMALE_LABEL,
      AppConstants.SEX_UNKNOWN: AppConstants.SEX_UNKNOWN_LABEL,
    };
    final String? selected = await showModalBottomSheet<String>(
      context: context,
      builder: (BuildContext ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: options
              .map(
                (String e) => ListTile(
                  title: Text(labels[e] ?? e),
                  trailing: e == _sex ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.of(ctx).pop(e),
                ),
              )
              .toList(),
        ),
      ),
    );
    if (!mounted || selected == null) return;
    setState(() => _sex = selected);
  }

  Future<void> _selectType() async {
    final String? selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: AppConstants.CUSTOMER_TYPES.map((String type) {
            return ListTile(
              leading: CustomerTypeBadge(type: type, fontSize: 13),
              title: Text('$type 类'),
              trailing: type == _type ? const Icon(Icons.check) : null,
              onTap: () => Navigator.of(ctx).pop(type),
            );
          }).toList(),
        ),
      ),
    );
    if (!mounted || selected == null) return;
    setState(() => _type = selected);
  }

  Future<void> _pickContactAt() async {
    final DateTime now = DateTime.now();
    final DateTime? date = await showDatePicker(
      context: context,
      initialDate: _contactAt,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 5),
    );
    if (date == null || !mounted) return;
    final TimeOfDay? time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_contactAt),
    );
    if (time == null || !mounted) return;
    setState(() {
      _contactAt =
          DateTime(date.year, date.month, date.day, time.hour, time.minute);
    });
  }

  Future<void> _openTagManage() async {
    await context.push('/tag-manage');
    if (!mounted) return;
    await _loadLabels();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final String name = _nameController.text.trim();
    final String phone1 = _phone1Controller.text.trim();
    final String phone2 = _phone2Controller.text.trim();
    final String plot = _plotController.text.trim();
    final String room = _roomController.text.trim();
    final String area = _areaController.text.trim();
    final String remark = _remarkController.text.trim();
    final int interval = (int.tryParse(_intervalController.text.trim()) ?? 0)
        .clamp(0, AppConstants.MAX_INTERVAL_DAYS)
        .toInt();

    final Customer? existing = widget.initialCustomer;
    // 保留 note 里已有的键（批次归属、拨号状态、情况标记、跟进记录等）
    final Map<String, dynamic> extra =
        existing == null ? <String, dynamic>{} : NumberMeta.raw(existing);
    extra['backupPhone'] = phone2.isEmpty ? null : phone2;
    extra['remark'] = remark.isEmpty ? null : remark;
    extra['plot'] = plot.isEmpty ? null : plot;
    extra['room'] = room.isEmpty ? null : room;
    extra['area'] = area.isEmpty ? null : area;
    extra['type'] = _type;
    extra['contactAt'] = _contactAt.toIso8601String();
    extra['intervalDays'] = interval;
    if (_sex == AppConstants.SEX_UNKNOWN) {
      extra.remove('sex');
    } else {
      extra['sex'] = _sex;
    }
    // 单选标签存 Customer.tag，旧的多标签数组不再保留
    extra.remove('tags');
    extra.remove('industries');

    final Customer customer = Customer()
      ..name = name
      ..phone = phone1
      ..tag = _label
      ..rating = existing?.rating ?? 1
      ..createdAt = existing?.createdAt ?? DateTime.now()
      ..note = jsonEncode(extra);
    if (existing != null) {
      customer.id = existing.id;
    }

    await ref.read(customerListProvider.notifier).saveCustomer(customer);
    if (!mounted) return;
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final bool isEditing = widget.initialCustomer != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(isEditing ? '编辑客户' : '添加客户'),
        actions: <Widget>[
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
          children: <Widget>[
            _sectionTitle('基本信息'),
            _inputRow(
              label: '姓名',
              controller: _nameController,
              hintText: '请输入姓名',
              validator: _validateName,
            ),
            _actionRow(
              label: '性别*',
              value: _sexLabel,
              onTap: _selectSex,
            ),
            _inputRow(
              label: AppConstants.LABEL_PHONE1,
              requiredMark: true,
              controller: _phone1Controller,
              hintText: '请输入电话号码',
              keyboardType: TextInputType.phone,
              validator: _validatePhone,
            ),
            _inputRow(
              label: AppConstants.LABEL_PHONE2,
              controller: _phone2Controller,
              hintText: '请输入备用号码（格式同电话1）',
              keyboardType: TextInputType.phone,
              validator: _validateOptionalPhone,
            ),
            _inputRow(
              label: AppConstants.LABEL_PLOT,
              controller: _plotController,
              hintText: '请输入楼盘',
            ),
            _inputRow(
              label: AppConstants.LABEL_ROOM,
              controller: _roomController,
              hintText: '请输入房号',
            ),
            _inputRow(
              label: AppConstants.LABEL_AREA,
              controller: _areaController,
              hintText: '请输入面积',
              keyboardType: TextInputType.number,
            ),
            _multilineRow(
              label: '备注',
              controller: _remarkController,
              hintText: '请输入备注',
            ),
            _sectionTitle('客户信息'),
            _typeRow(),
            _actionRow(
              label: AppConstants.LABEL_CONTACT_TIME,
              value: _dateTimeFormat.format(_contactAt),
              onTap: _pickContactAt,
            ),
            _intervalRow(),
            _sectionTitle('标签（单选）'),
            _labelSection(),
          ],
        ),
      ),
    );
  }

  Widget _typeRow() {
    return Column(
      children: <Widget>[
        ListTile(
          title: const Text(
            AppConstants.LABEL_CUSTOMER_TYPE,
            style: _labelStyle,
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              CustomerTypeBadge(type: _type, fontSize: 13),
              const SizedBox(width: 6),
              Icon(
                Icons.chevron_right,
                color: Colors.black.withValues(alpha: 0.35),
              ),
            ],
          ),
          onTap: _selectType,
        ),
        _divider(),
      ],
    );
  }

  Widget _intervalRow() {
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: <Widget>[
              const Expanded(
                flex: 3,
                child: Text(
                  AppConstants.LABEL_INTERVAL_DAYS,
                  style: _labelStyle,
                ),
              ),
              Expanded(
                flex: 5,
                child: TextFormField(
                  controller: _intervalController,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.right,
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly,
                  ],
                  validator: _validateInterval,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    hintText: '请输入间隔天数',
                    border: InputBorder.none,
                    isDense: true,
                    suffixText: AppConstants.LABEL_DAYS_SUFFIX,
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: Align(
            alignment: Alignment.centerRight,
            child: Text(
              '${AppConstants.LABEL_NEXT_CONTACT}：'
              '${_dateTimeFormat.format(_nextContact)}',
              style: const TextStyle(fontSize: 13, color: AppColors.PRIMARY),
            ),
          ),
        ),
        _divider(),
      ],
    );
  }

  Widget _labelSection() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                '${AppConstants.LABEL_TAG}（单选）',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.black.withValues(alpha: 0.45),
                ),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: _openTagManage,
                icon: const Icon(Icons.tune, size: 18),
                label: const Text('管理'),
              ),
            ],
          ),
          Wrap(
            children: _labels
                .map(
                  (String label) => TagText(
                    label: label,
                    selected: _label == label,
                    onTap: () => setState(() => _label = label),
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

  Widget _divider() => const Divider(height: 1);

  Widget _inputRow({
    required String label,
    bool requiredMark = false,
    required TextEditingController controller,
    required String hintText,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
  }) {
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: <Widget>[
              Expanded(
                flex: 3,
                child: Text.rich(
                  TextSpan(
                    children: <InlineSpan>[
                      TextSpan(text: label, style: _labelStyle),
                      if (requiredMark)
                        const TextSpan(
                          text: '*',
                          style:
                              TextStyle(fontSize: 16, color: AppColors.ERROR),
                        ),
                    ],
                  ),
                ),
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
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(label, style: _labelStyle),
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
      children: <Widget>[
        ListTile(
          title: Text(label, style: _labelStyle),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                value.isEmpty ? (placeholder ?? '') : value,
                style: TextStyle(
                  fontSize: 16,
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
