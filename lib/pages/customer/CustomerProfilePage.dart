import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../components/CommonToast.dart';
import '../../components/CustomerTypeBadge.dart';
import '../../constants/AppConstants.dart';
import '../../services/NumberMeta.dart';
import '../../utils/CallUtils.dart';
import '../../viewmodels/Customer.dart';
import '../../viewmodels/CustomerProvider.dart';
import 'AddCustomer.dart';

const Color _accent = Color(0xFF3D7CF6);
const Color _blueDeep = Color(0xFF2C4A9A);
const Color _blueSoft = Color(0xFF4A78F0);
const Color _textMain = Color(0xFF333333);
const Color _textSub = Color(0xFF999999);
const Color _pageBg = Color(0xFFF5F6F8);

/// 客户资料页（从客户列表点客户进入）：
/// 顶部编辑 / 删除；标签显示在原来「初访」的位置；
/// 联络计划 = 联络时间 + 间隔（天）输入 + 唯一一行「下次联络」；
/// 跟进记录可添加（仅文字，时间自动）与点击删除。
class CustomerProfilePage extends ConsumerStatefulWidget {
  const CustomerProfilePage({super.key, required this.customer});

  final Customer customer;

  @override
  ConsumerState<CustomerProfilePage> createState() =>
      _CustomerProfilePageState();
}

class _CustomerProfilePageState extends ConsumerState<CustomerProfilePage> {
  late Customer _customer = widget.customer;
  late final TextEditingController _intervalController =
      TextEditingController(text: '${NumberMeta.intervalDaysOf(_customer)}');

  int _interval = 0;
  bool _busy = false;

  static final DateFormat _dateTimeFormat =
      DateFormat(AppConstants.DATE_FORMAT_DATE_TIME);

  @override
  void initState() {
    super.initState();
    _interval = NumberMeta.intervalDaysOf(_customer);
  }

  @override
  void dispose() {
    _intervalController.dispose();
    super.dispose();
  }

  String get _displayName {
    final String name = _customer.name.trim();
    if (name.isEmpty || name == _customer.phone.trim()) return '未填写';
    return name;
  }

  DateTime get _contactAt => NumberMeta.effectiveContactAtOf(_customer);

  DateTime get _nextContact => _contactAt.add(Duration(days: _interval));

  String _format(DateTime time) => _dateTimeFormat.format(time);

  Future<void> _reload() async {
    final List<Customer> all =
        await ref.read(storageServiceProvider).getAllCustomers();
    Customer? latest;
    for (final Customer item in all) {
      if (item.id == _customer.id) {
        latest = item;
        break;
      }
    }
    if (!mounted || latest == null) return;
    setState(() {
      _customer = latest!;
      _interval = NumberMeta.intervalDaysOf(_customer);
      _intervalController.text = '$_interval';
    });
  }

  Future<void> _onBack() async {
    await _saveInterval(_intervalController.text);
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<void> _saveInterval(String raw) async {
    final int parsed = int.tryParse(raw.trim()) ?? 0;
    final int days = parsed.clamp(0, AppConstants.MAX_INTERVAL_DAYS).toInt();
    if (days == NumberMeta.intervalDaysOf(_customer)) {
      if (mounted && days != _interval) setState(() => _interval = days);
      return;
    }
    NumberMeta.setContactPlan(_customer, intervalDays: days);
    await ref
        .read(storageServiceProvider)
        .updateCustomers(<Customer>[_customer]);
    if (!mounted) return;
    setState(() => _interval = days);
  }

  Future<void> _edit() async {
    await _saveInterval(_intervalController.text);
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) =>
            AddCustomerPage(initialCustomer: _customer),
      ),
    );
    await _reload();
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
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
                _buildRecordsCard(),
              ],
            ),
          ),
          _buildBottomButton(),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    final String type = NumberMeta.typeOf(_customer);
    final String label = NumberMeta.labelOf(_customer);
    final String? phone2 = NumberMeta.backupPhoneOf(_customer);
    final DateTime? lastCall = NumberMeta.dialedAtOf(_customer);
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
                    icon: const Icon(Icons.arrow_back_ios_new,
                        size: 20, color: Colors.white),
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
                    onPressed: _edit,
                    icon: const Icon(Icons.edit_outlined, color: Colors.white),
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
                      CustomerTypeBadge(type: type, fontSize: 13),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          label,
                          style: const TextStyle(
                              fontSize: 12, color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '联系人：$_displayName',
                    style: const TextStyle(fontSize: 17, color: Colors.white),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '电话1：${_customer.phone}',
                    style: const TextStyle(fontSize: 16, color: Colors.white),
                  ),
                  if (phone2 != null) ...<Widget>[
                    const SizedBox(height: 6),
                    Text(
                      '电话2：$phone2',
                      style: const TextStyle(fontSize: 16, color: Colors.white),
                    ),
                  ],
                  if (lastCall != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      '${AppConstants.LABEL_LAST_CALL}：${_format(lastCall)}',
                      style: const TextStyle(
                          fontSize: 13, color: Color(0xFFCFD8F5)),
                    ),
                  ],
                ],
              ),
            ),
          ],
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
          _kvRow(AppConstants.LABEL_CONTACT_TIME, _format(_contactAt)),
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

  Widget _buildRecordsCard() {
    final List<FollowRecord> records =
        NumberMeta.recordsOf(_customer).reversed.toList();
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
                const Text(
                  AppConstants.LABEL_FOLLOW_RECORDS,
                  style: TextStyle(
                    fontSize: 16,
                    color: _textMain,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _addRecord,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text(AppConstants.LABEL_ADD_RECORD),
                ),
              ],
            ),
          ),
          if (records.isEmpty)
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
                onTap: () => _deleteRecord(record),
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

  Widget _kvRow(String label, String value, {bool highlight = false}) {
    return Padding(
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
        ],
      ),
    );
  }

  Widget _buildBottomButton() {
    return SafeArea(
      top: false,
      child: Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: SizedBox(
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
            label: const Text('拨打电话', style: TextStyle(fontSize: 18)),
            onPressed: _busy ? null : _dial,
          ),
        ),
      ),
    );
  }

  Future<void> _addRecord() async {
    final TextEditingController controller = TextEditingController();
    final String? text = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text(AppConstants.LABEL_ADD_RECORD),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 3,
          decoration:
              const InputDecoration(hintText: AppConstants.HINT_RECORD_INPUT),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text(AppConstants.BTN_CANCEL),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text(AppConstants.BTN_CONFIRM),
          ),
        ],
      ),
    );
    controller.dispose();
    if (text == null || text.trim().isEmpty || !mounted) return;
    NumberMeta.addRecord(_customer, text, at: DateTime.now());
    await ref
        .read(storageServiceProvider)
        .updateCustomers(<Customer>[_customer]);
    if (!mounted) return;
    setState(() {});
    CommonToast.success('已添加跟进记录', context: context);
  }

  Future<void> _deleteRecord(FollowRecord record) async {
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
    if (!NumberMeta.removeRecord(_customer, record)) return;
    await ref
        .read(storageServiceProvider)
        .updateCustomers(<Customer>[_customer]);
    if (!mounted) return;
    setState(() {});
    CommonToast.success('已删除跟进记录', context: context);
  }

  Future<void> _dial() async {
    if (_busy) return;
    await _saveInterval(_intervalController.text);
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      // 从资料页拨打电话视为一次联络：联络时间更新为当前时间
      NumberMeta.setContactPlan(_customer, contactAt: DateTime.now());
      await ref
          .read(storageServiceProvider)
          .updateCustomers(<Customer>[_customer]);
      if (!mounted) return;
      setState(() {});
      await CallUtils.makeCall(context, _customer.phone);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
