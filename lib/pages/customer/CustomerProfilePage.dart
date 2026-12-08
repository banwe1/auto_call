import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../components/CommonToast.dart';
import '../../components/CustomerTypeBadge.dart';
import '../../constants/AppConstants.dart';
import '../../services/DialStatsStore.dart';
import '../../services/NumberMeta.dart';
import '../../services/TagLibrary.dart';
import '../../utils/CallUtils.dart';
import '../../viewmodels/Customer.dart';
import '../../viewmodels/CustomerProvider.dart';

const Color _accent = Color(0xFF3D7CF6);
const Color _blueDeep = Color(0xFF2C4A9A);
const Color _blueSoft = Color(0xFF4A78F0);
const Color _textMain = Color(0xFF333333);
const Color _textSub = Color(0xFF999999);
const Color _pageBg = Color(0xFFF5F6F8);

/// 客户资料页：字段就地编辑，电话1/电话2 独立记录，单套联络计划。
class CustomerProfilePage extends ConsumerStatefulWidget {
  const CustomerProfilePage({super.key, required this.customer});

  final Customer customer;

  @override
  ConsumerState<CustomerProfilePage> createState() =>
      _CustomerProfilePageState();
}

class _CustomerProfilePageState extends ConsumerState<CustomerProfilePage> {
  late final Customer _customer = widget.customer;
  late final TextEditingController _intervalController =
      TextEditingController(text: '${NumberMeta.intervalDaysOf(_customer)}');

  int _interval = 0;
  bool _busy = false;
  bool _saving = false;
  bool _popped = false;
  List<String> _labels = <String>[
    AppConstants.DEFAULT_LABEL,
    ...AppConstants.PRESET_TAGS,
  ];

  static final DateFormat _dateTimeFormat =
      DateFormat(AppConstants.DATE_FORMAT_DATE_TIME);

  @override
  void initState() {
    super.initState();
    _interval = NumberMeta.intervalDaysOf(_customer);
    _loadLabels();
  }

  @override
  void dispose() {
    _intervalController.dispose();
    super.dispose();
  }

  String get _displayName {
    final String name = _customer.name.trim();
    if (_isNameMissing) return AppConstants.LABEL_EMPTY_VALUE;
    return name;
  }

  bool get _isNameMissing {
    final String name = _customer.name.trim();
    return name.isEmpty || name == _customer.phone.trim();
  }

  String get _sexLabel {
    switch (NumberMeta.sexOf(_customer)) {
      case AppConstants.SEX_MALE:
        return AppConstants.SEX_MALE_LABEL;
      case AppConstants.SEX_FEMALE:
        return AppConstants.SEX_FEMALE_LABEL;
      default:
        return AppConstants.SEX_UNKNOWN_LABEL;
    }
  }

  DateTime get _contactAt => NumberMeta.effectiveContactAtOf(_customer);

  DateTime get _nextContact => _contactAt.add(Duration(days: _interval));

  String _format(DateTime time) => _dateTimeFormat.format(time);

  Future<void> _loadLabels() async {
    final List<String> library = await TagLibrary.loadAll();
    if (!mounted) return;
    setState(() {
      _labels = <String>{
        AppConstants.DEFAULT_LABEL,
        ...library,
        NumberMeta.labelOf(_customer),
      }.toList();
    });
  }

  Future<void> _persist() async {
    await ref
        .read(storageServiceProvider)
        .updateCustomers(<Customer>[_customer]);
    await ref
        .read(customerListProvider.notifier)
        .updateCustomerInPlace(_customer);
  }

  Future<void> _mutate(void Function() change) async {
    change();
    await _persist();
    if (mounted) setState(() {});
  }

  Future<void> _onBack() async {
    if (_saving || _popped) return;
    _saving = true;
    await _saveInterval(_intervalController.text);
    if (!mounted) return;
    _popped = true;
    Navigator.of(context).pop(true);
  }

  Future<void> _saveInterval(String raw) async {
    final int parsed = int.tryParse(raw.trim()) ?? 0;
    final int days = parsed.clamp(0, AppConstants.MAX_INTERVAL_DAYS).toInt();
    if (days == NumberMeta.intervalDaysOf(_customer)) {
      if (mounted && days != _interval) setState(() => _interval = days);
      return;
    }
    NumberMeta.setContactPlan(_customer, intervalDays: days);
    await _persist();
    if (mounted) setState(() => _interval = days);
  }

  Future<String?> _editText({
    required String title,
    required String initial,
    String? hint,
    int maxLines = 1,
    TextInputType? keyboardType,
    String? Function(String value)? validator,
  }) async {
    final TextEditingController controller =
        TextEditingController(text: initial);
    String? error;
    final String? result = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setLocal) {
            return AlertDialog(
              title: Text(title),
              content: TextField(
                controller: controller,
                autofocus: true,
                maxLines: maxLines,
                keyboardType: keyboardType,
                decoration: InputDecoration(hintText: hint, errorText: error),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text(AppConstants.BTN_CANCEL),
                ),
                TextButton(
                  onPressed: () {
                    final String value = controller.text.trim();
                    final String? message = validator?.call(value);
                    if (message != null) {
                      setLocal(() => error = message);
                      return;
                    }
                    Navigator.of(ctx).pop(value);
                  },
                  child: const Text(AppConstants.BTN_CONFIRM),
                ),
              ],
            );
          },
        );
      },
    );
    controller.dispose();
    return result;
  }

  Future<void> _editName() async {
    final String? value = await _editText(
      title: AppConstants.LABEL_CONTACT_NAME,
      initial:
          _displayName == AppConstants.LABEL_EMPTY_VALUE ? '' : _customer.name,
      hint: '请输入姓名',
      validator: (String text) => text.isEmpty ? '请输入姓名' : null,
    );
    if (value == null || !mounted) return;
    await _mutate(() => _customer.name = value);
  }

  Future<void> _editPhone(int slot) async {
    final String current = slot == 1
        ? _customer.phone
        : (NumberMeta.backupPhoneOf(_customer) ?? '');
    final String? value = await _editText(
      title: slot == 1 ? AppConstants.LABEL_PHONE1 : AppConstants.LABEL_PHONE2,
      initial: current,
      hint: slot == 1 ? '请输入电话号码' : '请输入备用号码',
      keyboardType: TextInputType.phone,
      validator: (String text) {
        if (slot == 1 && text.isEmpty) return '请输入电话号码';
        if (text.isNotEmpty && !RegExp(r'^\+?\d{6,20}$').hasMatch(text)) {
          return '请输入正确的电话号码';
        }
        final String other = slot == 1
            ? (NumberMeta.backupPhoneOf(_customer) ?? '')
            : _customer.phone.trim();
        if (text.isNotEmpty && other.isNotEmpty && text == other) {
          return '电话1和电话2不能相同';
        }
        return null;
      },
    );
    if (value == null || !mounted) return;
    await _mutate(() {
      if (slot == 1) {
        _customer.phone = value;
      } else {
        NumberMeta.setText(_customer, 'backupPhone', value);
      }
    });
  }

  Future<void> _editField(String key, String title, String hint) async {
    final dynamic rawValue = NumberMeta.raw(_customer)[key];
    final String? value = await _editText(
      title: title,
      initial: rawValue is String ? rawValue : '',
      hint: hint,
    );
    if (value == null || !mounted) return;
    await _mutate(() => NumberMeta.setText(_customer, key, value));
  }

  Future<void> _editRemark() async {
    final String? value = await _editText(
      title: AppConstants.LABEL_REMARK,
      initial: NumberMeta.remarkOf(_customer) ?? '',
      hint: '请输入备注',
      maxLines: 3,
    );
    if (value == null || !mounted) return;
    await _mutate(() => NumberMeta.setText(_customer, 'remark', value));
  }

  Future<void> _editType() async {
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
              trailing: type == NumberMeta.typeOf(_customer)
                  ? const Icon(Icons.check)
                  : null,
              onTap: () => Navigator.of(ctx).pop(type),
            );
          }).toList(),
        ),
      ),
    );
    if (selected == null || !mounted) return;
    await _mutate(() => NumberMeta.setType(_customer, selected));
  }

  Future<void> _editLabel() async {
    final String? selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: _labels
              .map(
                (String label) => ListTile(
                  title: Text(label),
                  trailing: label == NumberMeta.labelOf(_customer)
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () => Navigator.of(ctx).pop(label),
                ),
              )
              .toList(),
        ),
      ),
    );
    if (selected == null || !mounted) return;
    await _mutate(() => NumberMeta.setLabel(_customer, selected));
  }

  Future<void> _editSex() async {
    const List<String> values = <String>[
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
          children: values
              .map(
                (String value) => ListTile(
                  title: Text(labels[value] ?? value),
                  trailing: value == NumberMeta.sexOf(_customer)
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () => Navigator.of(ctx).pop(value),
                ),
              )
              .toList(),
        ),
      ),
    );
    if (selected == null || !mounted) return;
    await _mutate(() => NumberMeta.setSex(_customer, selected));
  }

  Future<void> _pickContactAt() async {
    final DateTime now = DateTime.now();
    final DateTime current = _contactAt;
    final DateTime? date = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 5),
    );
    if (date == null || !mounted) return;
    final TimeOfDay? time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (time == null || !mounted) return;
    final DateTime picked =
        DateTime(date.year, date.month, date.day, time.hour, time.minute);
    await _mutate(
        () => NumberMeta.setContactPlan(_customer, contactAt: picked));
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop) _onBack();
      },
      child: Scaffold(
        backgroundColor: _pageBg,
        body: Column(
          children: <Widget>[
            _buildHeader(),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
                children: <Widget>[
                  _buildPlanCard(),
                  const SizedBox(height: 10),
                  _buildRecordSection(1),
                  if ((NumberMeta.backupPhoneOf(_customer) ?? '')
                      .isNotEmpty) ...<Widget>[
                    const SizedBox(height: 10),
                    _buildRecordSection(2),
                  ],
                ],
              ),
            ),
            _buildBottomButton(),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final String type = NumberMeta.typeOf(_customer);
    final String label = NumberMeta.labelOf(_customer);
    final String plot = NumberMeta.plotOf(_customer);
    final String room = NumberMeta.roomOf(_customer);
    final String area = NumberMeta.areaOf(_customer);
    final String? phone2 = NumberMeta.backupPhoneOf(_customer);
    final bool phone2Missing = phone2 == null || phone2.isEmpty;
    final DateTime? lastCall = NumberMeta.dialedAtOf(_customer);
    final String remark = NumberMeta.remarkOf(_customer) ?? '';
    final int lastDuration = lastCall == null
        ? 0
        : (NumberMeta.isConnected(_customer)
            ? NumberMeta.durationSecOf(_customer)
            : 0);
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: <Color>[_blueDeep, _blueSoft],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            SizedBox(
              height: 48,
              child: Row(
                children: <Widget>[
                  IconButton(
                    onPressed: _onBack,
                    icon: const Icon(
                      Icons.arrow_back_ios_new,
                      size: 20,
                      color: Colors.white,
                    ),
                  ),
                  const Expanded(
                    child: Center(
                      child: Text(
                        AppConstants.TITLE_CUSTOMER_PROFILE,
                        style: TextStyle(fontSize: 18, color: Colors.white),
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _deleteCustomer,
                    icon: const Icon(Icons.delete_outline, color: Colors.white),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      InkWell(
                        onTap: _editType,
                        child: CustomerTypeBadge(type: type, fontSize: 13),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        onTap: _editLabel,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            label,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      InkWell(
                        onTap: _editSex,
                        child: Text(
                          _sexLabel,
                          style: const TextStyle(
                            fontSize: 13,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 0,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      const Text(
                        '联系人:',
                        style: TextStyle(fontSize: 17, color: Colors.white),
                      ),
                      _headerValue(
                        plot.isEmpty ? AppConstants.LABEL_EMPTY_VALUE : plot,
                        underline: plot.isEmpty,
                        onTap: () {
                          _editField('plot', AppConstants.LABEL_PLOT, '请输入楼盘');
                        },
                      ),
                      _headerValue(
                        room.isEmpty ? AppConstants.LABEL_EMPTY_VALUE : room,
                        underline: room.isEmpty,
                        onTap: () {
                          _editField('room', AppConstants.LABEL_ROOM, '请输入房号');
                        },
                      ),
                      _headerValue(
                        _displayName,
                        underline: _isNameMissing,
                        onTap: _editName,
                      ),
                      _headerValue(
                        area.isEmpty ? AppConstants.LABEL_EMPTY_VALUE : area,
                        underline: area.isEmpty,
                        onTap: () {
                          _editField('area', AppConstants.LABEL_AREA, '请输入面积');
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _phoneValue(
                          AppConstants.LABEL_PHONE1,
                          _customer.phone,
                          underline: _customer.phone.trim().isEmpty,
                          onTap: () => _editPhone(1),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _phoneValue(
                          AppConstants.LABEL_PHONE2,
                          phone2Missing
                              ? AppConstants.LABEL_ADD_PHONE2
                              : phone2,
                          underline: phone2Missing,
                          onTap: () => _editPhone(2),
                        ),
                      ),
                    ],
                  ),
                  if (lastCall != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      '${AppConstants.LABEL_LAST_CALL}:'
                      '${formatDuration(lastDuration)}/${_format(lastCall)}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFFCFD8F5),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  InkWell(
                    onTap: _editRemark,
                    child: Text(
                      '${AppConstants.LABEL_REMARK}:'
                      '${remark.isEmpty ? AppConstants.LABEL_EMPTY_VALUE : remark}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFFCFD8F5),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _headerValue(
    String text, {
    required bool underline,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Text(
        text,
        style: TextStyle(
          fontSize: 17,
          color: Colors.white,
          decoration:
              underline ? TextDecoration.underline : TextDecoration.none,
          decorationColor: const Color(0x66FFFFFF),
        ),
      ),
    );
  }

  Widget _phoneValue(
    String label,
    String value, {
    required bool underline,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Text(
        '$label:$value',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 16,
          color: Colors.white,
          decoration:
              underline ? TextDecoration.underline : TextDecoration.none,
          decorationColor: const Color(0x66FFFFFF),
        ),
      ),
    );
  }

  Widget _buildPlanCard() {
    return Container(
      width: double.infinity,
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
      child: Column(
        children: <Widget>[
          _kvRow(
            AppConstants.LABEL_CONTACT_TIME,
            _format(_contactAt),
            onTap: _pickContactAt,
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: <Widget>[
                const Text(
                  AppConstants.LABEL_INTERVAL_DAYS,
                  style: TextStyle(fontSize: 16, color: _textMain),
                ),
                const Spacer(),
                SizedBox(
                  width: 90,
                  child: TextField(
                    controller: _intervalController,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.right,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    decoration: const InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: '0',
                    ),
                    onChanged: (String value) {
                      final int days = (int.tryParse(value) ?? 0)
                          .clamp(0, AppConstants.MAX_INTERVAL_DAYS)
                          .toInt();
                      setState(() => _interval = days);
                    },
                    onSubmitted: _saveInterval,
                    onEditingComplete: () =>
                        _saveInterval(_intervalController.text),
                  ),
                ),
                const Text(
                  AppConstants.LABEL_DAYS_SUFFIX,
                  style: TextStyle(fontSize: 16, color: _textMain),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          _kvRow(
            AppConstants.LABEL_NEXT_CONTACT,
            _format(_nextContact),
            highlight: true,
          ),
        ],
      ),
    );
  }

  Widget _buildRecordSection(int phoneSlot) {
    final bool enabled = phoneSlot == 1 ||
        (NumberMeta.backupPhoneOf(_customer) ?? '').isNotEmpty;
    final List<FollowRecord> records =
        NumberMeta.recordsOf(_customer, phoneSlot: phoneSlot).reversed.toList();
    final String title = phoneSlot == 1
        ? AppConstants.LABEL_PHONE1_RECORDS
        : AppConstants.LABEL_PHONE2_RECORDS;
    return Container(
      width: double.infinity,
      color: Colors.white,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 0),
            child: Row(
              children: <Widget>[
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    color: _textMain,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: enabled ? () => _addRecord(phoneSlot) : null,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text(AppConstants.LABEL_ADD_RECORD),
                ),
              ],
            ),
          ),
          if (!enabled)
            const Padding(
              padding: EdgeInsets.fromLTRB(14, 4, 14, 16),
              child: Text(
                AppConstants.MSG_PHONE2_NOT_FILLED,
                style: TextStyle(fontSize: 14, color: _textSub),
              ),
            )
          else if (records.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(14, 4, 14, 16),
              child: Text(
                AppConstants.MSG_NO_CONTENT,
                style: TextStyle(fontSize: 14, color: _textSub),
              ),
            )
          else
            ...records.map(
              (FollowRecord record) => InkWell(
                onTap: () => _deleteRecord(record, phoneSlot),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        record.text,
                        style: const TextStyle(fontSize: 15, color: _textMain),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _format(record.at),
                        style: const TextStyle(fontSize: 12, color: _textSub),
                      ),
                      const SizedBox(height: 8),
                      const Divider(height: 1),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _kvRow(
    String label,
    String value, {
    bool highlight = false,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: <Widget>[
            Text(label, style: const TextStyle(fontSize: 16, color: _textMain)),
            const Spacer(),
            Text(
              value,
              style: TextStyle(
                fontSize: 16,
                color: highlight ? _accent : _textMain,
                fontWeight: highlight ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
            if (onTap != null) ...<Widget>[
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right, size: 18, color: _textSub),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBottomButton() {
    final String? phone2 = NumberMeta.backupPhoneOf(_customer);
    final bool hasPhone2 = phone2 != null && phone2.isNotEmpty;
    return SafeArea(
      top: false,
      child: Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: hasPhone2
            ? Row(
                children: <Widget>[
                  Expanded(
                    child: _dialButton(
                      '${AppConstants.LABEL_PHONE1}拨打',
                      () => _dial(1),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _dialButton(
                      '${AppConstants.LABEL_PHONE2}拨打',
                      () => _dial(2),
                    ),
                  ),
                ],
              )
            : _dialButton('拨打电话', () => _dial(1)),
      ),
    );
  }

  Widget _dialButton(String label, VoidCallback onPressed) {
    return SizedBox(
      height: 48,
      width: double.infinity,
      child: ElevatedButton.icon(
        style: ElevatedButton.styleFrom(
          backgroundColor: _accent,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6),
          ),
        ),
        icon: const Icon(Icons.call, size: 20),
        label: Text(label, style: const TextStyle(fontSize: 18)),
        onPressed: _busy ? null : onPressed,
      ),
    );
  }

  Future<void> _deleteCustomer() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('删除客户'),
        content: Text('确定删除「$_displayName」吗？'),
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
    await ref.read(customerListProvider.notifier).deleteCustomer(_customer.id);
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<void> _addRecord(int phoneSlot) async {
    if (phoneSlot == 2 && (NumberMeta.backupPhoneOf(_customer) ?? '').isEmpty) {
      CommonToast.show(AppConstants.MSG_PHONE2_NOT_FILLED, context: context);
      return;
    }
    final String title = phoneSlot == 1
        ? AppConstants.LABEL_PHONE1_RECORDS
        : AppConstants.LABEL_PHONE2_RECORDS;
    final String? text = await _editText(
      title: title,
      initial: '',
      hint: AppConstants.HINT_RECORD_INPUT,
      maxLines: 3,
      validator: (String value) => value.isEmpty ? '请输入跟进内容' : null,
    );
    if (text == null || !mounted) return;
    NumberMeta.addRecord(
      _customer,
      text,
      at: DateTime.now(),
      phoneSlot: phoneSlot,
    );
    await _persist();
    if (!mounted) return;
    setState(() {});
    CommonToast.success('已添加跟进记录', context: context);
  }

  Future<void> _deleteRecord(FollowRecord record, int phoneSlot) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text(AppConstants.LABEL_FOLLOW_RECORDS),
        content: const Text(AppConstants.MSG_DELETE_RECORD_CONFIRM),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(AppConstants.BTN_CANCEL),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(AppConstants.BTN_CONFIRM),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    if (!NumberMeta.removeRecord(_customer, record, phoneSlot: phoneSlot)) {
      return;
    }
    await _persist();
    if (!mounted) return;
    setState(() {});
    CommonToast.success('已删除跟进记录', context: context);
  }

  Future<void> _dial(int slot) async {
    if (_busy) return;
    final String number = slot == 2
        ? (NumberMeta.backupPhoneOf(_customer) ?? '')
        : _customer.phone.trim();
    if (number.isEmpty) {
      CommonToast.show(AppConstants.MSG_PHONE2_NOT_FILLED, context: context);
      return;
    }
    await _saveInterval(_intervalController.text);
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      NumberMeta.setContactPlan(_customer, contactAt: DateTime.now());
      await _persist();
      if (!mounted) return;
      setState(() {});
      await CallUtils.makeCall(context, number);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
