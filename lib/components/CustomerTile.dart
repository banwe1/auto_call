import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../constants/AppConstants.dart';
import '../services/NumberMeta.dart';
import '../viewmodels/Customer.dart';
import 'CustomerTypeBadge.dart';

/// 客户列表卡片：按需求只展示 5 行信息，有值才显示、每行最多 1 行
/// 1) 客户类型 + 楼盘 + 联系人
/// 2) 电话1 + 电话2
/// 3) 备注
/// 4) 上次通话时间
/// 5) 最后一条跟进记录
class CustomerTile extends StatelessWidget {
  const CustomerTile({
    super.key,
    required this.customer,
    required this.onTap,
    this.onLongPress,
  });

  final Customer customer;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  static final DateFormat _dateTimeFormat =
      DateFormat(AppConstants.DATE_FORMAT_DATE_TIME);

  /// 展示用姓名：空或等于手机号时显示「未填写」
  static String _displayName(Customer customer) {
    final String name = customer.name.trim();
    if (name.isEmpty || name == customer.phone.trim()) return '未填写';
    return name;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final String type = NumberMeta.typeOf(customer);
    final String name = _displayName(customer);
    final String plot = NumberMeta.plotOf(customer);
    final String remark = NumberMeta.remarkOf(customer) ?? '';
    final String? backupPhone = NumberMeta.backupPhoneOf(customer);
    final DateTime? lastCall = NumberMeta.dialedAtOf(customer);
    final FollowRecord? lastRecord = NumberMeta.lastRecordOf(customer);

    final List<String> line1 = <String>[
      if (plot.isNotEmpty) '${AppConstants.LABEL_PLOT}：$plot',
      '${AppConstants.LABEL_CONTACT_NAME}：$name',
    ];
    final List<String> line2 = <String>[
      '${AppConstants.FIELD_PHONE}${customer.phone}',
      if (backupPhone != null) '${AppConstants.FIELD_PHONE}$backupPhone',
    ];

    return Card(
      elevation: theme.cardTheme.elevation,
      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  CustomerTypeBadge(type: type),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _line(
                      line1.join('    '),
                      colorScheme.onSurface,
                      15,
                      FontWeight.w500,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              _line(
                line2.join('    '),
                colorScheme.onSurface.withValues(alpha: 0.75),
                14,
              ),
              if (remark.isNotEmpty) ...<Widget>[
                const SizedBox(height: 4),
                _line('备注：$remark', _subColor(colorScheme), 13),
              ],
              if (lastCall != null) ...<Widget>[
                const SizedBox(height: 4),
                _line(
                  '${AppConstants.LABEL_LAST_CALL}：'
                  '${_dateTimeFormat.format(lastCall)}',
                  _subColor(colorScheme),
                  13,
                ),
              ],
              if (lastRecord != null) ...<Widget>[
                const SizedBox(height: 4),
                _line(
                  '${AppConstants.LABEL_LAST_RECORD}：${lastRecord.text}',
                  _subColor(colorScheme),
                  13,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static Color _subColor(ColorScheme colorScheme) =>
      colorScheme.onSurface.withValues(alpha: 0.55);

  static Widget _line(
    String text,
    Color color,
    double fontSize, [
    FontWeight fontWeight = FontWeight.normal,
  ]) {
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: fontSize,
        color: color,
        fontWeight: fontWeight,
      ),
    );
  }
}
