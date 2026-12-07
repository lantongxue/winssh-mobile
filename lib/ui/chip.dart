import 'package:flutter/material.dart';

import 'style.dart';
import 'tokens.dart';

/// ui/FilterChip：主机列表的协议/状态筛选片（自绘 solid，双端同源）。
///
/// V2 胶囊形态：未选中为卡片面 + 1px 描边；选中态为 primaryContainer 浅蓝底 +
/// 柔和主色描边；可选 [dotColor] 渲染洋红等前置状态小圆点。
class AppFilterChip extends StatelessWidget {
  const AppFilterChip({
    super.key,
    required this.label,
    this.count,
    this.selected = false,
    this.dotColor,
    this.onTap,
  });

  final String label;
  final String? count;
  final bool selected;
  final Color? dotColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final theme = Theme.of(context);
    final classic = AppStyle.isClassic(context);
    final bg = classic
        ? (selected ? t.primaryContainer : t.card)
        : (selected ? t.accent : t.secondary);
    final borderColor = classic
        ? (selected ? t.primary.withValues(alpha: 0.40) : t.border)
        : (selected ? t.primary : t.secondary);
    final fg = classic
        ? (selected ? t.onPrimaryContainer : t.mutedForeground)
        : (selected ? t.primary : t.mutedForeground);
    return Semantics(
      button: true,
      selected: selected,
      label: count == null ? label : '$label $count',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: AppMotion.of(context, AppMotion.fast),
          curve: AppMotion.curve,
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 11),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(AppRadius.full),
            border: Border.all(color: borderColor, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dotColor != null) ...[
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.fade,
                softWrap: false,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: fg,
                ),
              ),
              if (count != null) ...[
                const SizedBox(width: 4),
                Text(
                  count!,
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontFamily: 'JetBrains Mono',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: fg.withValues(alpha: selected ? 0.9 : 0.7),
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
