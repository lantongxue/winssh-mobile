import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import 'style.dart';
import 'tokens.dart';

/// ui/ListItem：分组行，主文本 + 次文本 + 尾随件，支持选中与触摸态。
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
    // HyperOS 体系：原版 MiuixBasicComponent（2:5:3 约束 + headline1/body2 + MiuixPressable）。
    if (AppStyle.isMiuix(context)) {
      final mc = MiuixTheme.of(context).colors;
      final selectedTitleColor = selected
          ? MiuixBasicComponentColors(
              color: mc.onTertiaryContainer,
              disabledColor: mc.disabledOnSecondaryVariant,
            )
          : null;
      final customContent = (titleWidget != null || subtitleWidget != null)
          ? <Widget>[
              titleWidget ??
                  MiuixText(
                    title,
                    fontSize: MiuixTheme.of(context)
                        .textStyles
                        .headline1
                        .fontSize,
                    fontWeight: FontWeight.w500,
                    color: selected ? mc.onTertiaryContainer : mc.onBackground,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              if (subtitleWidget != null)
                subtitleWidget!
              else if (subtitle != null)
                MiuixText(
                  subtitle!,
                  fontSize: MiuixTheme.of(context).textStyles.body2.fontSize,
                  color: mc.onSurfaceVariantSummary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ]
          : null;
      Widget item = MiuixBasicComponent(
        title: customContent == null ? title : null,
        titleColor: selectedTitleColor,
        summary: customContent == null ? subtitle : null,
        content: customContent,
        startAction: leading,
        endActions: trailing == null ? null : [trailing!],
        insideMargin: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        onClick: onTap,
      );
      if (selected) {
        item = DecoratedBox(
          decoration: ShapeDecoration(
            color: mc.tertiaryContainer,
            shape: const MiuixSquircleBorder(cornerRadius: 12),
          ),
          child: item,
        );
      }
      if (onLongPress != null) {
        item = GestureDetector(
          behavior: HitTestBehavior.translucent,
          onLongPress: onLongPress,
          child: item,
        );
      }
      return item;
    }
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
    // 经典 Material 作为未知视觉值的安全回退。
    final t = context.tokens;
    return ListTile(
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
}
