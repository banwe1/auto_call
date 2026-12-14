import 'dart:convert';
import 'dart:io';

/// PC Hub 本地配置：只保存数据库路径，不保存任何密钥或口令。
///
/// 位置固定为 `%APPDATA%\auto_call\config.json`（plan.md §21.17）。
class PcHubConfig {
  const PcHubConfig({required this.dbPath});

  final String dbPath;

  static File configFile() {
    final String appData =
        Platform.environment['APPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Platform.environment['HOME'] ??
        Directory.current.path;
    return File(
      <String>[
        appData,
        'auto_call',
        'config.json',
      ].join(Platform.pathSeparator),
    );
  }

  /// 同步读取（文件很小，且在首帧前执行）；损坏时回退默认路径。
  static PcHubConfig loadSync({required String defaultDbPath}) {
    final File file = configFile();
    if (!file.existsSync()) {
      return PcHubConfig(dbPath: defaultDbPath);
    }
    try {
      final dynamic decoded = jsonDecode(file.readAsStringSync());
      if (decoded is Map) {
        final String path = '${decoded['dbPath'] ?? ''}'.trim();
        if (path.isNotEmpty) return PcHubConfig(dbPath: path);
      }
    } catch (_) {
      // 配置损坏时使用默认路径，不阻塞启动。
    }
    return PcHubConfig(dbPath: defaultDbPath);
  }

  Future<void> save() async {
    final File file = configFile();
    await file.parent.create(recursive: true);
    await file.writeAsString(
      const JsonEncoder.withIndent('  ')
          .convert(<String, dynamic>{'version': 1, 'dbPath': dbPath}),
      flush: true,
    );
  }

  /// 更新数据库路径并落盘。
  static Future<PcHubConfig> updateDbPath(String dbPath) async {
    final PcHubConfig config = PcHubConfig(dbPath: dbPath);
    await config.save();
    return config;
  }
}
