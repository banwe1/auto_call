import 'package:auto_call_contract/auto_call_contract.dart';

/// 导入时被跳过的一行（用于导入完成弹窗的异常明细，最多展示前若干条）。
class PcSkippedRow {
  const PcSkippedRow({
    required this.sheet,
    required this.row,
    required this.reason,
  });

  /// 工作表名（CSV/单表可用文件名或 `Sheet1`）。
  final String sheet;

  /// Excel 行号（1 基，便于对照原文件）。
  final int row;

  /// 跳过原因（中文，直接展示给用户）。
  final String reason;

  @override
  String toString() => '$sheet 第 $row 行：$reason';
}

/// PC 端 Excel/CSV 导入结果。
///
/// 只描述“这一批文件解析结果”，落库由 `PcHubServer.importContacts` 负责。
class PcContactImportResult {
  PcContactImportResult({
    required this.contacts,
    required this.validCount,
    required this.skippedCount,
    required this.skippedDetails,
    this.autoFilledYearCount = 0,
    this.unparsedRecordLines = 0,
    this.invalidCallLogCount = 0,
    Map<String, int>? perSheet,
  }) : perSheet = perSheet ?? <String, int>{};

  /// 成功解析出的联系人（已做号码清洗与记录归一）。
  final List<CustomerContact> contacts;
  final int validCount;
  final int skippedCount;

  /// 异常明细，最多保留前 20 条。
  final List<PcSkippedRow> skippedDetails;

  /// 跟进记录中“自动补全年份”的条目数。
  final int autoFilledYearCount;

  /// 跟进记录中“完全无法解析、原样保留”的行数。
  final int unparsedRecordLines;

  /// X/Y/Z 通话记录中无法解析、已跳过的行数。
  final int invalidCallLogCount;

  /// 每个工作表成功导入的条数。
  final Map<String, int> perSheet;

  bool get isEmpty => contacts.isEmpty;
}
