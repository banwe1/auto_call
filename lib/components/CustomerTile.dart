import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../viewmodels/Customer.dart';
import '../services/NumberMeta.dart';
import '../constants/AppConstants.dart';

/// 客户列表项组件
class CustomerTile extends StatelessWidget {
  final Customer customer;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// 点击红心切换收藏（为 null 时红心只展示、不可点）
  final VoidCallback? onFavoriteToggle;

  const CustomerTile({
    super.key,
    required this.customer,
    required this.onTap,
    this.onLongPress,
    this.onFavoriteToggle,
  });

  /// 创建时间格式：yyyy年MM月dd日 HH:mm:ss（DateFormat 构造较重，复用一份）
  static final DateFormat _createdAtFormat =
      DateFormat(AppConstants.DATE_FORMAT_FULL);

  /// 展示用姓名：空或等于手机号时显示「未填写」
  /// （历史数据里导入的号码会把 name 存成手机号）
  static String _displayName(Customer customer) {
    final String name = customer.name.trim();
    if (name.isEmpty || name == customer.phone.trim()) return '未填写';
    return name;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    // 标签：最多展示 3 个，其余折叠为 +N
    final List<String> tags = NumberMeta.tagsOf(customer);
    const int maxVisibleTags = 3;
    final List<String> visibleTags = tags.take(maxVisibleTags).toList();
    final int hiddenTagCount = tags.length - visibleTags.length;
    // 跟进状态：旧数据归一化后展示，保证文字与配色一致
    final String followStatus =
        AppConstants.normalizeFollowStatus(customer.tag.trim());
    final bool favorite = NumberMeta.isFavorite(customer);

    return Card(
      elevation: theme.cardTheme.elevation,
      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: ListTile(
        onTap: onTap,
        onLongPress: onLongPress,
        dense: true,
        visualDensity: VisualDensity.compact,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        title: Row(
          children: [
            // 跟进状态标签：初访蓝 / 意向绿 / 报价红 / 成交橙 / 流失黑
            if (followStatus.isNotEmpty) ...<Widget>[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppConstants.followStatusColor(customer.tag),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  followStatus,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
              const SizedBox(width: 8),
            ],
            // 姓名显示
            Flexible(
              child: Text(
                '${AppConstants.FIELD_CONTACT}${_displayName(customer)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colorScheme.onSurface,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 6),
            // 收藏红心（note.fav），点击切换
            Semantics(
              button: true,
              label: favorite
                  ? AppConstants.LABEL_FAVORITE_CANCEL
                  : AppConstants.LABEL_FAVORITE,
              child: InkResponse(
                onTap: onFavoriteToggle,
                radius: 18,
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(
                    favorite ? Icons.favorite : Icons.favorite_border,
                    size: 18,
                    color: favorite
                        ? AppColors.FAVORITE
                        : colorScheme.onSurface.withValues(alpha: 0.3),
                  ),
                ),
              ),
            ),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 6),
            // 电话显示
            Text(
              '${AppConstants.FIELD_PHONE}${customer.phone}',
              style: TextStyle(
                  color: colorScheme.onSurface.withValues(alpha: 0.7)),
            ),
            if (visibleTags.isNotEmpty) ...<Widget>[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: <Widget>[
                  ...visibleTags.map(
                    (String tag) => Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        tag,
                        style: TextStyle(
                          fontSize: 11,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  if (hiddenTagCount > 0)
                    Text(
                      '+$hiddenTagCount',
                      style: TextStyle(
                        fontSize: 11,
                        color: colorScheme.onSurface.withValues(alpha: 0.5),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 2),
            Row(
              children: [
                // 创建时间：yyyy年MM月dd日 HH:mm:ss
                Expanded(
                  child: Text(
                    _createdAtFormat.format(customer.createdAt),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colorScheme.onSurface.withValues(alpha: 0.5),
                      fontSize: 12,
                    ),
                  ),
                ),
                // 评分星级（右对齐：实心黄 / 空心灰）
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: List.generate(5, (index) {
                    return Icon(
                      index < customer.rating ? Icons.star : Icons.star_border,
                      size: 16,
                      color: index < customer.rating
                          ? Colors.amber
                          : colorScheme.onSurface.withValues(alpha: 0.2),
                    );
                  }),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
