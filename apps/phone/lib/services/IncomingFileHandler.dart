import 'package:flutter/material.dart';

import '../components/CommonToast.dart';
import '../pages/customer/CustomerImportPage.dart';
import '../pages/import/ImportPage.dart';
import '../routes/AppRouter.dart';
import 'IncomingFileChannel.dart';
import 'ImportService.dart';
import 'ImportSettings.dart';

/// 上一次处理的文件签名与时间，用于去重（覆盖「推送」与「补拉」对同一文件的重复触发）。
String? _lastSignature;
int _lastHandledAtMs = 0;

bool _isDuplicate(IncomingFile file) {
  final int now = DateTime.now().millisecondsSinceEpoch;
  final String signature =
      '${file.name}#${file.bytes.length}#${file.bytes.isEmpty ? 0 : file.bytes.first}';
  if (signature == _lastSignature && (now - _lastHandledAtMs) < 3000) {
    return true;
  }
  _lastSignature = signature;
  _lastHandledAtMs = now;
  return false;
}

/// 处理「用本 App 打开 / 分享到本 App」传入的文件：
///
/// 复用与 [FileImportPage._pickFile] 完全一致的解析链路（`decodeBytes` 多编码识别
/// + `parseText` 号码清洗），解析出号码后打开现有导入向导并预置号码。
/// 不自动落库——仍由用户在向导里确认归属/去重/汇总后才保存。
Future<void> handleIncomingFile(IncomingFile file) async {
  // 原生「onOpenFile 推送」与启动后「getPendingOpenFile 补拉」可能同时拿到同一文件，
  // 这里按签名 + 短时间窗去重，避免重复弹出导入向导。
  if (_isDuplicate(file)) return;

  // xlsx 客户资料：直接进入「导入客户」流程（工作表名 = 客户标签）
  final String lowerName = file.name.toLowerCase();
  if (lowerName.endsWith('.xlsx') || lowerName.endsWith('.xls')) {
    _openCustomerImport(file);
    return;
  }

  final int parseType = await ImportSettings.load();
  final bool allowLandline = ImportSettings.allowLandline(parseType);

  final (String text, String charset) =
      await ImportService.decodeBytes(file.bytes);
  final ImportParseResult result = ImportService.parseText(
    text,
    options: ImportOptions(allowLandline: allowLandline, dedupe: false),
    charsetName: charset,
  );

  if (result.entries.isEmpty) {
    CommonToast.error('「${file.name}」里没有解析到有效号码');
    return;
  }

  _openImport(result.entries, file.name);
}

/// 打开「导入客户」页并预置表格字节（分享/打开 xlsx 时）
void _openCustomerImport(IncomingFile file, {int attempt = 0}) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final NavigatorState? nav = appNavigatorKey.currentState;
    if (nav == null) {
      if (attempt < 30) _openCustomerImport(file, attempt: attempt + 1);
      return;
    }
    nav.push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => CustomerImportPage(
          initialBytes: file.bytes,
          initialName: file.name,
        ),
      ),
    );
  });
}

/// 导航器在冷启动首帧前可能尚未挂载，等一帧再推入导入向导。
void _openImport(List<ImportEntry> entries, String sourceName,
    {int attempt = 0}) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final NavigatorState? nav = appNavigatorKey.currentState;
    if (nav == null) {
      // 极端情况下导航器还没挂载：再等一帧（设上限，避免无限等待）
      if (attempt < 30) {
        _openImport(entries, sourceName, attempt: attempt + 1);
      }
      return;
    }
    nav.push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => ImportPage(
          initialEntries: entries,
          sourceName: sourceName,
        ),
      ),
    );
  });
}
