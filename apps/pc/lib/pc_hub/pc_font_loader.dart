import 'dart:io';

import 'package:flutter/services.dart';

/// 自定义字体在 Flutter 中的注册名（设置页与表格共用）。
const String kCustomFontFamily = 'PcCustomFont';

/// 本地字体导入允许的扩展名。
const List<String> kCustomFontExtensions = <String>['ttf', 'otf'];

/// 注册本地 ttf/otf 字体；文件缺失或解析失败返回 false（调用方回落系统字体）。
Future<bool> loadPcCustomFont(String path) async {
  final String trimmed = path.trim();
  if (trimmed.isEmpty) return false;
  try {
    final File file = File(trimmed);
    if (!await file.exists()) return false;
    final Uint8List bytes = await file.readAsBytes();
    if (bytes.isEmpty) return false;
    final ByteData data = ByteData.view(bytes.buffer);
    final FontLoader loader = FontLoader(kCustomFontFamily)
      ..addFont(Future<ByteData>.value(data));
    await loader.load();
    return true;
  } catch (_) {
    // 字体损坏或平台不支持时静默回落，不阻塞启动与表格渲染。
    return false;
  }
}
