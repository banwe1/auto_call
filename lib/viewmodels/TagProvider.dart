import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/TagLibrary.dart';

/// 标签库（预设 + 自定义）。
///
/// 编辑页与筛选面板共用；标签管理页增删后调用 ref.invalidate 刷新。
final FutureProvider<List<String>> tagLibraryProvider =
    FutureProvider<List<String>>((ref) => TagLibrary.loadAll());
