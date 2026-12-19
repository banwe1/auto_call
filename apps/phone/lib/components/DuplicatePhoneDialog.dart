import 'package:flutter/material.dart';

import '../services/CustomerBatchService.dart';
import '../viewmodels/Customer.dart';

Future<DuplicatePhonePolicy?> showDuplicatePhoneDialog(
  BuildContext context,
  List<DuplicatePhoneGroup> groups,
) {
  return showDialog<DuplicatePhonePolicy>(
    context: context,
    builder: (BuildContext ctx) {
      return AlertDialog(
        title: Text('发现 ${groups.length} 个重复号码'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text('这些号码出现在多个联系人中：'),
              const SizedBox(height: 8),
              ...groups.take(5).map(
                    (DuplicatePhoneGroup group) => Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        '${group.phone}（${group.customers.map(_nameOf).join('、')}）',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ),
              if (groups.length > 5) Text('…另有 ${groups.length - 5} 个重复号码'),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(
              DuplicatePhonePolicy.skipAll,
            ),
            child: const Text('跳过全部'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(
              DuplicatePhonePolicy.keepFirst,
            ),
            child: const Text('只保留第一个'),
          ),
        ],
      );
    },
  );
}

String _nameOf(Customer customer) {
  final String name = customer.name.trim();
  if (name.isEmpty || name == customer.phone.trim()) return customer.phone;
  return name;
}
