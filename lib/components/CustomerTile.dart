import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../constants/AppConstants.dart';
import '../services/DialStatsStore.dart';
import '../services/NumberMeta.dart';
import '../viewmodels/Customer.dart';
import 'CustomerTypeBadge.dart';

/// 客户列表卡片：按需求只展示 5 行信息，有值才显示、每行最多 1 行
/// 1) 客户类型 + 联系人（楼盘 / 房号 / 姓名 / 面积）
/// 2) 电话1 + 电话2（电话2 为空不显示）
/// 3) 备注
/// 4) 上次通话（时长 / 时间）
/// 5) 最后一条跟进记录（两个号码中最新）
class CustomerTile extends StatelessWidget {
  const CustomerTile({
    super.key,
    required this.customer,
    required this.onTap,
    this.onLongPress,
    this.selected,
    this.onSelectChanged,
  });

  final Customer customer;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// 批量选择模式：null=不显示复选框
  final bool? selected;
  final ValueChanged<bool>? onSelectChanged;

  bool get _selectable => onSelectChanged != null;

  static final DateFormat _dateTimeFormat =
      DateFormat(AppConstants.DATE_FORMAT_DATE_TIME);

  /// 展示用姓名：空或等于手机号时显示「未填写」
  static String _displayName(Customer customer) {
    final String name = customer.name.trim();
    if (name.isEmpty || name == customer.phone.trim()) {
      return AppConstants.LABEL_EMPTY_VALUE;
    }
    return name;
  }

  /// 上次通话文案：1分30秒/2024/11/28 17:57:49；未接通按 0 秒展示。
  static String lastCallText(Customer customer) {
    final DateTime? at = NumberMeta.dialedAtOf(customer);
    if (at == null) return '';
    final int duration = NumberMeta.isConnected(customer)
        ? NumberMeta.durationSecOf(customer)
        : 0;
    return '${AppConstants.LABEL_LAST_CALL}:'
        '${formatDuration(duration)}/${_dateTimeFormat.format(at)}';
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final String type = NumberMeta.typeOf(customer);
    final String name = _displayName(customer);
    final String plot = NumberMeta.plotOf(customer);
    final String room = NumberMeta.roomOf(customer);
    final String area = NumberMeta.areaOf(customer);
    final String remark = NumberMeta.remarkOf(customer) ?? '';
    final String? backupPhone = NumberMeta.backupPhoneOf(customer);
    final String lastCall = lastCallText(customer);
    final FollowRecord? lastRecord = NumberMeta.latestRecordOf(customer);
    final int recordSlot = NumberMeta.latestRecordSlotOf(customer);

    final List<String> contactParts = <String>[
      if (plot.isNotEmpty) plot,
      if (room.isNotEmpty) room,
      name,
      if (area.isNotEmpty) area,
    ];
    final List<String> phoneParts = <String>[
      '${AppConstants.LABEL_PHONE1}:${customer.phone}',
      if (backupPhone != null) '${AppConstants.LABEL_PHONE2}:$backupPhone',
    ];
    final String recordText = lastRecord == null
        ? ''
        : '${AppConstants.LABEL_LAST_RECORD}:'
            '${recordSlot == 2 ? '${AppConstants.LABEL_PHONE2}:' : ''}'
            '${lastRecord.text}';

    return Card(
      elevation: theme.cardTheme.elevation,
      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: InkWell(
        onTap: () {
          if (_selectable) {
            onSelectChanged!(!(selected ?? false));
          } else {
            onTap();
          }
        },
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  if (_selectable) ...<Widget>[
                    SizedBox(
                      width: 32,
                      height: 32,
                      child: Checkbox(
                        value: selected ?? false,
                        onChanged: (bool? value) =>
                            onSelectChanged!(value ?? false),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                  CustomerTypeBadge(type: type),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _line(
                      '${AppConstants.LABEL_CONTACT_NAME}:'
                      '${contactParts.join('')}',
                      colorScheme.onSurface,
                      15,
                      FontWeight.w500,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              _line(
                phoneParts.join('    '),
                colorScheme.onSurface.withValues(alpha: 0.75),
                14,
              ),
              if (remark.isNotEmpty) ...<Widget>[
                const SizedBox(height: 4),
                _line(
                  '${AppConstants.LABEL_REMARK}:$remark',
                  _subColor(colorScheme),
                  13,
                ),
              ],
              if (lastCall.isNotEmpty) ...<Widget>[
                const SizedBox(height: 4),
                _line(lastCall, _subColor(colorScheme), 13),
              ],
              if (recordText.isNotEmpty) ...<Widget>[
                const SizedBox(height: 4),
                _line(recordText, _subColor(colorScheme), 13),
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
