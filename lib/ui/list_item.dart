import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:forui/forui.dart';

import 'style.dart';
import 'theme.dart';
import 'tokens.dart';

/// 标记子树位于分组卡片内（如 [AppGroup]），供 Forui [AppListItem] 切换为
/// 与原版 [FTileGroup] 一致的满宽贴边高亮（零外缩进 + 直角填充由外层 [FCard] 裁切）。
class AppListCardScope extends InheritedWidget {
  const AppListCardScope({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppListCardScope>() != null;

  @override
  bool updateShouldNotify(AppListCardScope oldWidget) => false;
}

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
    // Forui 体系：原版 FItem；在分组卡片内对齐 FTileGroup 规范（零外缩进、满宽直角高亮
    // 由外层 FCard 超椭圆内路径无缝裁切），独立列表项保持圆角浮片高亮。
    if (AppStyle.isForui(context)) {
      final inCard = AppListCardScope.of(context);
      return ForuiThemeBridge(
        child: Builder(
          builder: (fCtx) {
            final theme = fCtx.theme;
            final fc = theme.colors;
            final hoverShape = inCard
                ? const RoundedSuperellipseBorder()
                : RoundedSuperellipseBorder(
                    borderRadius: theme.style.borderRadius.md,
                  );
            final itemStyle = FItemStyleDelta.delta(
              padding: inCard
                  ? EdgeInsetsGeometryDelta.value(EdgeInsets.zero)
                  : null,
              backgroundColor: FVariants.all(Colors.transparent),
              contentDecoration: FVariantsDelta.delta([
                FVariantOperation.base(
                  DecorationDelta.shapeDelta(
                    color: Colors.transparent,
                    shape: hoverShape,
                  ),
                ),
                FVariantOperation.exact(
                  {
                    FTappableVariant.hovered,
                    FTappableVariant.pressed,
                    FTappableVariant.selected,
                  },
                  DecorationDelta.shapeDelta(
                    color: fc.secondary,
                    shape: hoverShape,
                  ),
                ),
              ]),
              contentStyle: inCard
                  ? FItemContentStyleDelta.delta(
                      suffixedPadding: EdgeInsetsGeometryDelta.value(
                        const EdgeInsets.fromLTRB(15, 13.5, 13, 13.5),
                      ),
                      unsuffixedPadding: EdgeInsetsGeometryDelta.value(
                        const EdgeInsets.symmetric(
                          horizontal: 15,
                          vertical: 13.5,
                        ),
                      ),
                      prefixIconSpacing: 10,
                    )
                  : null,
              rawContentStyle: inCard
                  ? FRawItemContentStyleDelta.delta(
                      padding: EdgeInsetsGeometryDelta.value(
                        const EdgeInsets.fromLTRB(15, 13.5, 13, 13.5),
                      ),
                      prefixIconSpacing: 10,
                    )
                  : null,
            );
            if (titleWidget != null || subtitleWidget != null) {
              return FItem.raw(
                style: itemStyle,
                selected: selected,
                onPress: onTap,
                onLongPress: onLongPress,
                prefix: leading,
                child: Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            titleWidget ??
                                Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.typography.body.sm.copyWith(
                                    color: fc.foreground,
                                    fontWeight: selected
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                  ),
                                ),
                            if (subtitleWidget != null)
                              subtitleWidget!
                            else if (subtitle != null)
                              Text(
                                subtitle!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.typography.body.xs.copyWith(
                                  color: fc.mutedForeground,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (trailing != null) ...[
                        const SizedBox(width: AppSpacing.sm),
                        trailing!,
                      ],
                    ],
                  ),
                ),
              );
            }
            return FItem(
              style: itemStyle,
              selected: selected,
              onPress: onTap,
              onLongPress: onLongPress,
              prefix: leading,
              title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: subtitle == null
                  ? null
                  : Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
              suffix: trailing,
            );
          },
        ),
      );
    }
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
      item = ClipPath(
        // MiuixBasicComponent 内部的 MiuixPressable 遮罩默认无圆角裁剪；
        // 统一按 12dp 超椭圆裁剪，使悬停/按压态与选中态圆角保持一致。
        clipper: const ShapeBorderClipper(
          shape: MiuixSquircleBorder(cornerRadius: 12),
        ),
        child: item,
      );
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
