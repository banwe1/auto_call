import 'package:file_selector/file_selector.dart';

/// 选择 xlsx 导入 / 导出路径的入口。
///
/// 单独抽象一层是为了让 widget 测试可以注入 fake，避免触碰真实平台通道；
/// 生产环境用 [FileSelectorPcXlsxFileGateway] 弹出系统对话框。
abstract class PcXlsxFileGateway {
  /// 弹出「打开文件」对话框，返回用户选中的 xlsx 路径；取消返回 null。
  Future<String?> pickOpenXlsxPath();

  /// 弹出「另存为」对话框，返回用户确认的保存路径；取消返回 null。
  Future<String?> pickSaveXlsxPath(String suggestedName);
}

/// 基于 `file_selector` 的实现（Windows 走系统打开/保存对话框）。
class FileSelectorPcXlsxFileGateway implements PcXlsxFileGateway {
  const FileSelectorPcXlsxFileGateway();

  static const XTypeGroup _openTypeGroup = XTypeGroup(
    label: 'Excel / CSV',
    extensions: <String>['xlsx', 'xlsm', 'csv'],
  );

  static const XTypeGroup _saveTypeGroup = XTypeGroup(
    label: 'Excel 工作簿',
    extensions: <String>['xlsx'],
  );

  @override
  Future<String?> pickOpenXlsxPath() async {
    final XFile? file = await openFile(
      acceptedTypeGroups: const <XTypeGroup>[_openTypeGroup],
    );
    final String path = file?.path.trim() ?? '';
    return path.isEmpty ? null : path;
  }

  @override
  Future<String?> pickSaveXlsxPath(String suggestedName) async {
    final FileSaveLocation? location = await getSaveLocation(
      acceptedTypeGroups: const <XTypeGroup>[_saveTypeGroup],
      suggestedName: suggestedName,
    );
    final String path = location?.path.trim() ?? '';
    return path.isEmpty ? null : path;
  }
}
