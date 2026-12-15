import 'package:auto_call_pc/pc_hub/table/contact_records_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('跟进记录视图模型', () {
    test('按时间稳定升序：缺失在前，同时间保持原顺序', () {
      final Object raw = <Map<String, dynamic>>[
        <String, dynamic>{'at': '2026-12-02', 'text': '第二条'},
        <String, dynamic>{'at': '', 'text': '无时间'},
        <String, dynamic>{'at': '2026-12-01', 'text': '第一条'},
        <String, dynamic>{'at': '2026-12-02', 'text': '第二条-并列'},
      ];
      final List<PcRecordEntry> view = buildRecordView(raw);
      expect(
        view.map((PcRecordEntry entry) => entry.item['text']).toList(),
        <String>['无时间', '第一条', '第二条', '第二条-并列'],
      );
      expect(
        view.map((PcRecordEntry entry) => entry.sourceIndex).toList(),
        <int>[1, 2, 0, 3],
      );
    });

    test('倒序视图把最新记录放最前，导出仍用升序', () {
      final Object raw = <Map<String, dynamic>>[
        <String, dynamic>{'at': '2026-12-02', 'text': '第二条'},
        <String, dynamic>{'at': '', 'text': '无时间'},
        <String, dynamic>{'at': '2026-12-01', 'text': '第一条'},
        <String, dynamic>{'at': '2026-12-02', 'text': '第二条-并列'},
      ];
      final List<PcRecordEntry> displayed = buildRecordView(
        raw,
        descending: true,
      );
      expect(
        displayed.map((PcRecordEntry entry) => entry.item['text']).toList(),
        <String>['第二条-并列', '第二条', '第一条', '无时间'],
      );
      // 删除依赖原始下标，排序不能破坏 sourceIndex。
      expect(
        displayed.map((PcRecordEntry entry) => entry.sourceIndex).toList(),
        <int>[3, 0, 2, 1],
      );

      // 导出与落库读取保持升序，不能被展示顺序污染。
      final List<PcRecordEntry> exported = buildRecordView(raw);
      expect(
        exported.map((PcRecordEntry entry) => entry.item['text']).toList(),
        <String>['无时间', '第一条', '第二条', '第二条-并列'],
      );
    });

    test('latestRecordEntry 在乱序输入下取真正最新一条', () {
      final Object raw = <Map<String, dynamic>>[
        <String, dynamic>{'at': '2026-12-10', 'text': '最新'},
        <String, dynamic>{'at': '2026-12-01', 'text': '最早'},
      ];
      final PcRecordEntry? latest = latestRecordEntry(raw);
      expect(latest?.item['text'], '最新');
      expect(latest?.sourceIndex, 0);
    });

    test('视口高度与溢出判断边界', () {
      expect(recordsViewportMaxHeight(12.5), closeTo(168.75, 0.001));
      expect(
        recordHasOverflow(contentHeight: 200, viewportHeight: 168.75),
        isTrue,
      );
      expect(
        recordHasOverflow(contentHeight: 168.75, viewportHeight: 168.75),
        isFalse,
      );
      expect(
        recordHasOverflow(contentHeight: 169.0, viewportHeight: 168.75),
        isFalse,
      );
      expect(
        recordHasOverflow(contentHeight: 169.3, viewportHeight: 168.75),
        isTrue,
      );
    });
  });
}
