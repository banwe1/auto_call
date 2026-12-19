import 'package:flutter/material.dart';

import '../constants/AppConstants.dart';

/// 统一风格的文字标签：
/// - 选中：主题蓝 + 加粗
/// - 未选中：灰色常规
/// - 传入 [onDelete] 时在右侧显示 ✕（仅标签管理页使用）
///
/// 注意：外层不能用带 alignment 的 Container —— 那会让它在 Wrap 中撑满一行，
/// 变成竖向排列。这里用固定高度 + 由内容决定宽度的 SizedBox。
class TagText extends StatelessWidget {
  const TagText({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
    this.onDelete,
    this.fontSize = AppConstants.TAG_FONT_SIZE,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final Color color = selected
        ? colorScheme.primary
        : colorScheme.onSurface.withValues(alpha: 0.62);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        height: 36,
        child: Padding(
          padding:
              const EdgeInsets.symmetric(horizontal: AppConstants.TAG_GAP_H),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                label,
                style: TextStyle(
                  fontSize: fontSize,
                  color: color,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
              if (onDelete != null) ...<Widget>[
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: onDelete,
                  child: Icon(
                    Icons.close,
                    size: fontSize,
                    color: colorScheme.onSurface.withValues(alpha: 0.45),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
