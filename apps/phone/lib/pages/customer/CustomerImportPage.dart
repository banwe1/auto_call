import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../components/CommonToast.dart';
import '../../components/CustomAppBar.dart';
import '../../constants/AppConstants.dart';
import '../../services/CustomerXlsxService.dart';
import '../../viewmodels/Customer.dart';
import '../../viewmodels/CustomerProvider.dart';

const Color _accent = Color(0xFF3D7CF6);
const Color _textMain = Color(0xFF333333);
const Color _textSub = Color(0xFF999999);
const Color _pageBg = Color(0xFFF5F6F8);

/// 客户资料导入：xlsx 多工作表（工作表名 = 标签），解析后直接写入客户列表
class CustomerImportPage extends ConsumerStatefulWidget {
  const CustomerImportPage({super.key, this.initialBytes, this.initialName});

  /// 由「分享 / 用本 App 打开 xlsx」预置的表格字节
  final Uint8List? initialBytes;
  final String? initialName;

  @override
  ConsumerState<CustomerImportPage> createState() => _CustomerImportPageState();
}

class _CustomerImportPageState extends ConsumerState<CustomerImportPage> {
  CustomerImportResult? _result;
  String? _fileName;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final Uint8List? bytes = widget.initialBytes;
    if (bytes != null && bytes.isNotEmpty) {
      _fileName = widget.initialName ?? '表格.xlsx';
      WidgetsBinding.instance.addPostFrameCallback((_) => _parseBytes(bytes));
    }
  }

  Future<void> _pickFile() async {
    if (_busy) return;
    try {
      const XTypeGroup group = XTypeGroup(
        label: '客户表格',
        extensions: <String>['xlsx'],
      );
      final XFile? file =
          await openFile(acceptedTypeGroups: <XTypeGroup>[group]);
      if (file == null || !mounted) return;
      if (!file.name.toLowerCase().endsWith('.xlsx')) {
        CommonToast.show(AppConstants.MSG_IMPORT_XLSX_ONLY, context: context);
        return;
      }
      setState(() => _fileName = file.name);
      await _parseBytes(await file.readAsBytes());
    } catch (e) {
      if (mounted) CommonToast.error('读取文件失败：$e', context: context);
    }
  }

  Future<void> _parseBytes(Uint8List bytes) async {
    setState(() {
      _busy = true;
      _result = null;
    });
    try {
      final CustomerImportResult result = CustomerXlsxService.parse(bytes);
      if (!mounted) return;
      setState(() {
        _result = result;
        _busy = false;
      });
      if (result.drafts.isEmpty) {
        CommonToast.show(AppConstants.MSG_IMPORT_EMPTY, context: context);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      CommonToast.error('解析失败：$e', context: context);
    }
  }

  Future<void> _import() async {
    final CustomerImportResult? result = _result;
    if (result == null || result.drafts.isEmpty) {
      CommonToast.show(AppConstants.MSG_IMPORT_EMPTY, context: context);
      return;
    }
    setState(() => _busy = true);
    try {
      final DateTime now = DateTime.now();
      final List<Customer> customers = result.drafts
          .map((CustomerDraft d) => CustomerXlsxService.toCustomer(d, now))
          .toList();
      await ref.read(customerListProvider.notifier).importCustomers(customers);
      if (!mounted) return;
      CommonToast.success('已导入 ${customers.length} 个客户', context: context);
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        CommonToast.error('导入失败：$e', context: context);
      }
    }
  }

  Future<void> _downloadTemplate() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final Uint8List bytes = CustomerXlsxService.buildTemplateBytes();
      final String fileName =
          '客户模板_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.xlsx';
      final String? saved = await CustomerXlsxService.save(bytes, fileName);
      if (!mounted) return;
      if (saved == null) {
        CommonToast.show(AppConstants.MSG_TEMPLATE_UNSUPPORTED,
            context: context);
      } else {
        CommonToast.success('模板已保存到 $saved', context: context);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool canImport =
        !_busy && _result != null && _result!.drafts.isNotEmpty;
    return Scaffold(
      backgroundColor: _pageBg,
      appBar: CustomAppBar(
        title: AppConstants.TITLE_CUSTOMER_IMPORT,
        showDefaultActions: false,
        actions: <Widget>[
          AppBarButton(
            icon: Icons.download_outlined,
            label: AppConstants.LABEL_DOWNLOAD_TEMPLATE,
            onPressed: _downloadTemplate,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
        children: <Widget>[
          _buildIntro(),
          const SizedBox(height: 10),
          _buildFileCard(),
          if (_result != null) ...<Widget>[
            const SizedBox(height: 10),
            _buildSummary(_result!),
          ],
          const SizedBox(height: 22),
          SizedBox(
            height: 48,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: _accent,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4)),
              ),
              onPressed: canImport ? _import : null,
              child: _busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('开始导入', style: TextStyle(fontSize: 18)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIntro() {
    return Container(
      width: double.infinity,
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: const Text(
        '支持 xlsx 表格导入：一个工作表对应一个客户标签（工作表名即标签）。\n\n'
        '列：联络时间、间隔（天）、下次联络（导入忽略）、姓名、楼盘、房号、'
        '性别、面积、电话1、电话2、备注、跟进记录、客户类型（A~E）、'
        '电话2跟进记录。\n\n'
        '未填联络时间按导入时间；未填间隔按 0；电话1 缺失或无效的行会被跳过。',
        style: TextStyle(fontSize: 14, height: 1.6, color: _textMain),
      ),
    );
  }

  Widget _buildFileCard() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text('选择的文件',
                    style: TextStyle(fontSize: 12, color: _textSub)),
                const SizedBox(height: 4),
                Text(
                  _fileName ?? '尚未选择（仅支持 xlsx）',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    color: _fileName == null ? _textSub : _textMain,
                  ),
                ),
              ],
            ),
          ),
          TextButton.icon(
            onPressed: _busy ? null : _pickFile,
            icon: const Icon(Icons.folder_open, size: 18),
            label: const Text('选择文件'),
          ),
        ],
      ),
    );
  }

  Widget _buildSummary(CustomerImportResult result) {
    return Container(
      width: double.infinity,
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '共解析 ${result.total} 个客户',
            style: const TextStyle(
              fontSize: 16,
              color: _textMain,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (result.invalidRows > 0) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              '跳过 ${result.invalidRows} 行（电话1 缺失或无效）',
              style: const TextStyle(fontSize: 13, color: _textSub),
            ),
            if (result.invalidSamples.isNotEmpty)
              Text(
                result.invalidSamples.join('、'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: _textSub),
              ),
          ],
          const SizedBox(height: 8),
          ...result.perSheet.entries.map(
            (MapEntry<String, int> e) => Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '标签「${e.key}」：${e.value} 个',
                style: const TextStyle(fontSize: 14, color: _textMain),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
