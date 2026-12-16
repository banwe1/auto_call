import 'dart:io';

import 'package:auto_call_pc/pc_hub/pc_hub_ui_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PcHubUiState', () {
    test('JSON 往返保留列宽、列序、排序与筛选行状态', () {
      const PcHubUiState state = PcHubUiState(
        columnWidths: <String, double>{'name': 220, 'phone': 160.5},
        columnOrder: <String>['phone', 'name'],
        sortKeys: <String>['nextAt:asc', 'updatedAt:desc'],
        showFilterRow: true,
        searchExpanded: true,
        activeTag: 'VIP',
        pageSize: 50,
      );
      final PcHubUiState restored = PcHubUiState.fromJson(state.toJson());

      expect(restored, state);
      expect(restored.columnWidths['phone'], 160.5);
      expect(restored.columnOrder, <String>['phone', 'name']);
      expect(restored.sortKeys, <String>['nextAt:asc', 'updatedAt:desc']);
      expect(restored.showFilterRow, isTrue);
      expect(restored.searchExpanded, isTrue);
      expect(restored.activeTag, 'VIP');
      expect(restored.pageSize, 50);
    });

    test('工作表页签顺序 tagOrder 往返保留且可去重', () {
      const PcHubUiState state = PcHubUiState(
        activeTag: '微信',
        tagOrder: <String>['已签', '微信', '外地'],
      );
      final PcHubUiState restored = PcHubUiState.fromJson(state.toJson());
      expect(restored, state);
      expect(restored.tagOrder, <String>['已签', '微信', '外地']);

      final PcHubUiState deduped = PcHubUiState.fromJson(<String, dynamic>{
        'tagOrder': <dynamic>['A', 'A', '', 5, 'B'],
      });
      expect(deduped.tagOrder, <String>['A', 'B']);
    });

    test('新版界面偏好 JSON 往返并校验非法值', () {
      const PcHubUiState state = PcHubUiState(
        hiddenColumns: <String>['remark', 'records'],
        reminderFilter: 'overdue',
        dataFontFamily: '微软雅黑',
        dataFontSize: 15,
        uiScale: 1.1,
        customFontPath: 'C:/fonts/a.ttf',
      );
      final PcHubUiState restored = PcHubUiState.fromJson(state.toJson());

      expect(restored, state);
      expect(restored.hiddenColumns, <String>['remark', 'records']);
      expect(restored.reminderFilter, 'overdue');
      expect(restored.dataFontSize, 15);
      expect(restored.uiScale, 1.1);
      expect(restored.customFontPath, 'C:/fonts/a.ttf');

      final PcHubUiState bad = PcHubUiState.fromJson(<String, dynamic>{
        'reminderFilter': 'nope',
        'dataFontSize': 100,
        'uiScale': 9,
        'hiddenColumns': <dynamic>['ok', 'ok', 3, ''],
      });
      expect(bad.reminderFilter, 'all');
      expect(bad.dataFontSize, 12.5);
      expect(bad.uiScale, 1.0);
      expect(bad.hiddenColumns, <String>['ok']);
    });

    test('v8 页码与滚动偏移往返并校验非法值', () {
      const PcHubUiState state = PcHubUiState(
        currentPage: 7,
        scrollOffset: 1280.5,
      );
      final PcHubUiState restored = PcHubUiState.fromJson(state.toJson());
      expect(restored.currentPage, 7);
      expect(restored.scrollOffset, 1280.5);

      final PcHubUiState bad = PcHubUiState.fromJson(<String, dynamic>{
        'currentPage': -1,
        'scrollOffset': -2,
      });
      expect(bad.currentPage, 0);
      expect(bad.scrollOffset, 0);
      expect(
        PcHubUiState.fromJson(<String, dynamic>{'currentPage': 100001})
            .currentPage,
        0,
      );
      expect(
        PcHubUiState.fromJson(<String, dynamic>{'scrollOffset': 1e10})
            .scrollOffset,
        0,
      );
    });

    test('非法字段被丢弃，不抛异常', () {
      final PcHubUiState state = PcHubUiState.fromJson(<String, dynamic>{
        'columnWidths': <String, dynamic>{
          'name': -1,
          'phone': '160',
          'ok': 100,
        },
        'columnOrder': <dynamic>['name', 'name', 42, ''],
        'sortKeys': <dynamic>['nextAt:asc', 'broken', 7],
        'showFilterRow': 'yes',
      });

      expect(state.columnWidths, <String, double>{'ok': 100});
      expect(state.columnOrder, <String>['name']);
      expect(state.sortKeys, <String>['nextAt:asc']);
      expect(state.showFilterRow, isFalse);
    });

    test('相等性按内容比较', () {
      const PcHubUiState a = PcHubUiState(
        columnOrder: <String>['name'],
        sortKeys: <String>['name:asc'],
      );
      const PcHubUiState b = PcHubUiState(
        columnOrder: <String>['name'],
        sortKeys: <String>['name:asc'],
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a == a.copyWith(showFilterRow: true), isFalse);
    });
  });

  group('FilePcHubUiStateStorage', () {
    late Directory dir;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('pc_hub_ui_state');
    });

    tearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    test('文件不存在时返回默认值', () async {
      final FilePcHubUiStateStorage storage = FilePcHubUiStateStorage.atPath(
        File('${dir.path}/missing.json'),
      );
      expect(await storage.load(), PcHubUiState.empty);
    });

    test('内容损坏时回退默认值', () async {
      final File file = File('${dir.path}/broken.json');
      await file.writeAsString('{ not json');
      final FilePcHubUiStateStorage storage = FilePcHubUiStateStorage.atPath(
        file,
      );
      expect(await storage.load(), PcHubUiState.empty);
    });

    test('保存后可以读回，且不会留下临时文件', () async {
      final File file = File('${dir.path}/ui.json');
      final FilePcHubUiStateStorage storage = FilePcHubUiStateStorage.atPath(
        file,
      );
      const PcHubUiState state = PcHubUiState(
        columnWidths: <String, double>{'name': 180},
        columnOrder: <String>['name'],
        sortKeys: <String>['name:asc'],
        showFilterRow: true,
      );

      await storage.save(state);

      expect(await storage.load(), state);
      expect(File('${file.path}.tmp').existsSync(), isFalse);
    });
  });
}
