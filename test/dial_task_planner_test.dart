import 'dart:convert';

import 'package:auto_call_contract/auto_call_contract.dart' as contract;
import 'package:flutter_test/flutter_test.dart';

import 'package:auto_call/services/DialTaskPlanner.dart';
import 'package:auto_call/viewmodels/Customer.dart';

Customer _profile({
  int id = 1,
  String uid = 'u1',
  String name = '张三',
  String phone = '13800000001',
}) =>
    Customer()
      ..id = id
      ..name = name
      ..phone = phone
      ..tag = '客户'
      ..createdAt = DateTime(2026, 12, 1, 9)
      ..rating = 1
      ..note = jsonEncode(<String, dynamic>{'uid': uid});

void main() {
  test('优先使用 PC 下发的号码，名称也优先用任务名称', () {
    final Customer profile = _profile(phone: '13800000001');
    const contract.DialTask task = contract.DialTask(
      taskId: 't1',
      batchName: '批次',
      items: <contract.DialTaskItem>[
        contract.DialTaskItem(
          uid: 'u1',
          phone: '13900000002',
          name: 'PC 客户',
        ),
      ],
    );

    final DialTaskPlan plan = DialTaskPlanner.plan(
      task: task,
      byUid: <String, Customer>{'u1': profile},
    );

    expect(plan.items.length, 1);
    expect(plan.items.single.phone, '13900000002');
    expect(plan.items.single.name, 'PC 客户');
    expect(plan.items.single.profile, same(profile));
    expect(plan.skippedEmpty, 0);
  });

  test('任务号码为空时回退本地联系人号码与名称', () {
    final Customer profile = _profile(phone: '13800000001', name: '本地张三');
    const contract.DialTask task = contract.DialTask(
      taskId: 't2',
      batchName: '批次',
      items: <contract.DialTaskItem>[
        contract.DialTaskItem(uid: 'u1', phone: '  ', name: ' '),
      ],
    );

    final DialTaskPlan plan = DialTaskPlanner.plan(
      task: task,
      byUid: <String, Customer>{'u1': profile},
    );

    expect(plan.items.single.phone, '13800000001');
    expect(plan.items.single.name, '本地张三');
  });

  test('空号码跳过，格式化号码按数字去重，并可按号码关联联系人', () {
    final Customer profile = _profile(phone: '13800000001');
    const contract.DialTask task = contract.DialTask(
      taskId: 't3',
      batchName: '批次',
      items: <contract.DialTaskItem>[
        contract.DialTaskItem(uid: '', phone: '138-0000-0001', name: ''),
        contract.DialTaskItem(uid: '', phone: '13800000001', name: '重复'),
        contract.DialTaskItem(uid: '', phone: '', name: '空号'),
      ],
    );

    final DialTaskPlan plan = DialTaskPlanner.plan(
      task: task,
      byUid: const <String, Customer>{},
      byPhone: <String, Customer>{'13800000001': profile},
    );

    expect(plan.items.length, 1);
    expect(plan.items.single.phone, '138-0000-0001');
    expect(plan.items.single.name, '张三');
    expect(plan.items.single.profile, same(profile));
    expect(plan.skippedDuplicate, 1);
    expect(plan.skippedEmpty, 1);
  });

  test('没有任何号码时返回空计划', () {
    const contract.DialTask task = contract.DialTask(
      taskId: 't4',
      batchName: '批次',
      items: <contract.DialTaskItem>[
        contract.DialTaskItem(uid: 'u404', phone: '', name: '无号码'),
      ],
    );

    final DialTaskPlan plan = DialTaskPlanner.plan(
      task: task,
      byUid: const <String, Customer>{},
    );

    expect(plan.isEmpty, isTrue);
    expect(plan.skippedEmpty, 1);
  });
}
