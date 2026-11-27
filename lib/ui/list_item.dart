import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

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
    this.height = 60,
    this.titleWidget,
    this.subtitleWidget,
    this.padding = const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
  });

  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool selected;
  final double height;
  final Widget? titleWidget;
  final Widget? subtitleWidget;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return GlassListTile(
      leading: leading,
      title:
          titleWidget ??
          Text(
            title,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
          ),
      subtitle:
          subtitleWidget ??
          (subtitle != null
              ? Text(
                  subtitle!,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall,
                )
              : null),
      trailing: trailing,
      onTap: onTap,
      onLongPress: onLongPress,
      contentPadding: padding,
      isSelected: selected,
    );
  }
}
