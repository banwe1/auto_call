import 'package:flutter/material.dart';

import '../constants/AppConstants.dart';

/// 客户类型徽标：字母 + 背景色（A 红 / B 橙 / C 蓝 / D 绿 / E 黑）
class CustomerTypeBadge extends StatelessWidget {
  const CustomerTypeBadge({
    super.key,
    required this.type,
    this.fontSize = 12,
    this.padding = const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
  });

  final String type;
  final double fontSize;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final String normalized = AppConstants.normalizeCustomerType(type);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: AppConstants.customerTypeColor(normalized),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        normalized,
        style: TextStyle(
          color: Colors.white,
          fontSize: fontSize,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
