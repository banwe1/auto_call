import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/table/contact_table_columns.dart';
import 'package:auto_call_pc/pc_hub/table/contact_table_row_height_cache.dart';
import 'package:flutter_test/flutter_test.dart';

CustomerContact _contact({
  String uid = 'u1',
  String name = '张三',
  int version = 1,
  String remark = '重点客户',
}) {
  return CustomerContact(
    uid: uid,
    name: name,
    phone: '13800000000',
    tag: '客户',
    rating: 1,
    createdAt: DateTime(2026, 12, 1),
    note: <String, dynamic>{
      'uid': uid,
      'type': 'A',
      'remark': remark,
      'records': <Map<String, dynamic>>[
        <String, dynamic>{'at': '2026-12-08T10:00:00.000', 'text': '第一条记录'},
      ],
    },
    version: version,
    updatedAt: DateTime(2026, 12, 9),
  );
}

void main() {
  test('行高缓存命中、联系人替换后失效、布局变化清空', () {
    final ContactTableRowHeightCache cache = ContactTableRowHeightCache();
    void configure({double nameWidth = 150}) {
      cache.configure(
        columns: kContactTableColumns,
        widths: <String, double>{'name': nameWidth, 'records': 260},
        fontSize: 12.5,
        fontFamily: '',
        recordsMaxLines: 10,
        showGridBorders: false,
      );
    }

    configure();
    final CustomerContact contact = _contact();
    final double first = cache.heightFor(contact);
    final double second = cache.heightFor(contact);
    expect(second, first);
    expect(cache.computeCount, 1);
    expect(cache.length, 1);

    // 同一 UID 的对象被替换（内容/版本变化）后必须重算。
    final CustomerContact edited = _contact(version: 2, remark: '新的备注');
    final double changed = cache.heightFor(edited);
    expect(changed, isNotNull);
    expect(cache.computeCount, 2);
    expect(cache.length, 1);

    // 相同布局再次配置不清空缓存。
    configure();
    cache.heightFor(edited);
    expect(cache.computeCount, 2);

    // 列宽变化清空缓存并重算。
    configure(nameWidth: 90);
    cache.heightFor(edited);
    expect(cache.computeCount, 3);
  });

  test('缓存超过上限时按插入顺序淘汰最旧项', () {
    final ContactTableRowHeightCache cache = ContactTableRowHeightCache(
      maxEntries: 2,
    );
    cache.configure(
      columns: kContactTableColumns,
      widths: const <String, double>{},
      fontSize: 12.5,
      fontFamily: '',
      recordsMaxLines: 10,
      showGridBorders: false,
    );
    cache.heightFor(_contact(uid: 'a'));
    cache.heightFor(_contact(uid: 'b'));
    expect(cache.length, 2);
    cache.heightFor(_contact(uid: 'c'));
    expect(cache.length, 2);
  });
}
