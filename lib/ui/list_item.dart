import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'style.dart';
import 'tokens.dart';

/// ui/ListItem：liquid glass 分组行（GlassListTile），主文本 + 次文本 + 尾随件，
/// selected / 触摸态（§7.5）。在实色分组面内共享父层，零额外着色器开销。
class AppListItem extends StatelessWidget {
  const AppListItem({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.selected = false,
    this.titleWidget,
    this.subtitleWidget,
  });

  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool selected;
  final Widget? titleWidget;
  final Widget? subtitleWidget;

  @override
  Widget build(BuildContext context) {
    // 经典体系：M3 ListTile（同结构，token 换色；选中 tonal 底）。
    if (AppStyle.isClassic(context)) {
      final t = context.tokens;
      return ListTile(
        leading: leading,
        title: titleWidget ?? Text(title, overflow: TextOverflow.ellipsis),
        subtitle:
            subtitleWidget ??
            (subtitle != null
                ? Text(
                    subtitle!,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppFontSize.secondary,
                      color: t.mutedForeground,
                    ),
                  )
                : null),
        trailing: trailing,
        onTap: onTap,
        onLongPress: onLongPress,
        selected: selected,
        selectedTileColor: t.accent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        dense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.xs,
        ),
      );
    }
    // 行高/内边距完全交库默认（contentPadding 16×12，iOS grouped 行距）；
    // 自定义横向内边距会削掉纵向 12pt，导致文本溢出分组卡面。
    return GlassListTile(
      leading: leading,
      title: titleWidget ?? Text(title, overflow: TextOverflow.ellipsis),
      subtitle:
          subtitleWidget ??
          (subtitle != null
              ? Text(subtitle!, overflow: TextOverflow.ellipsis)
              : null),
      trailing: trailing,
      onTap: onTap,
      onLongPress: onLongPress,
      isSelected: selected,
    );
  }
}
