import 'dart:io';

import 'package:auto_call_contract/auto_call_contract.dart';
import 'package:auto_call_pc/pc_hub/pc_xlsx_fixed_template.dart';

/// 生成一个固定模板示例文件，便于用 Excel 直接打开验证格式。
///
/// 用法：
/// `dart run bin/pc_xlsx_export_demo.dart [输出路径]`
Future<void> main(List<String> args) async {
  final String path = args.isNotEmpty
      ? args.first
      : 'build/pc_fixed_template_demo.xlsx';
  final File file = File(path);
  await file.parent.create(recursive: true);
  await file.writeAsBytes(
    PcXlsxFixedTemplate.build(
      contacts: <CustomerContact>[_demoContact()],
      now: DateTime.now(),
    ),
  );
  stdout.writeln('Wrote ${file.absolute.path}');
}

CustomerContact _demoContact() {
  return CustomerContact(
    uid: 'demo-u1',
    name: '金地801张三88',
    phone: '13800138000',
    phone2: '13900139000',
    tag: '微信',
    rating: 1,
    createdAt: DateTime.now().subtract(const Duration(days: 1)),
    note: <String, dynamic>{
      'uid': 'demo-u1',
      'contactAt': DateTime.now().toIso8601String(),
      'intervalDays': 30,
      'type': 'B',
      'remark': '重点客户',
      'records': <Map<String, dynamic>>[
        <String, dynamic>{
          'at': DateTime.now().toIso8601String(),
          'text': '电话1记录',
        },
      ],
    },
    version: 1,
    updatedAt: DateTime.now(),
  );
}
