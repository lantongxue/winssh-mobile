import 'package:flutter/material.dart';

import 'style.dart';
import 'tokens.dart';

/// ui/FilterChip：主机列表的协议筛选片（自绘 solid，双端同源）。
///
/// 选中态用系统蓝 accent 底 + primary 描边/文字；未选中为 secondary 弱底。
/// 只引用主题 token，不写字面色值。
class AppFilterChip extends StatelessWidget {
  const AppFilterChip({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final theme = Theme.of(context);
    // 经典体系：M3 filter chip（8 圆角、outline 边、选中 secondaryContainer）。
    final classic = AppStyle.isClassic(context);
    final bg = classic
        ? (selected ? t.secondaryContainer : Colors.transparent)
        : (selected ? t.accent : t.secondary);
    final borderColor = classic
        ? (selected ? Colors.transparent : t.input)
        : (selected ? t.primary : t.secondary);
    final fg = classic
        ? (selected ? t.onSecondaryContainer : t.mutedForeground)
        : (selected ? t.primary : t.mutedForeground);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: AppMotion.of(context, AppMotion.fast),
          curve: AppMotion.curve,
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(
              classic ? AppRadius.md : AppRadius.full,
            ),
            border: Border.all(color: borderColor, width: 1),
          ),
          child: Center(
            widthFactor: 1,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.fade,
              softWrap: false,
              style: theme.textTheme.labelMedium?.copyWith(
                fontSize: AppFontSize.secondary,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
