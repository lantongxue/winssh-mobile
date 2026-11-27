import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'tokens.dart';

/// ui/Surface / Card：liquid glass 设计语言下的内容卡（§7.5）。
/// 内容卡用实色面（GlassContainer.card + solid）保证可读性——玻璃归导航/浮层，
/// 密集内容保实色（库设计指引 / iOS 26 inset-grouped）。[color] 非空时作 tint。
class AppSurface extends StatelessWidget {
  const AppSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.color,
    this.radius = AppRadius.md,
    this.bordered = true,
    this.clip = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final double radius;
  final bool bordered;
  final bool clip;

  @override
  Widget build(BuildContext context) {
    return GlassContainer.card(
      surfaceStyle: GlassSurfaceStyle.solid,
      padding: padding,
      color: color,
      clipBehavior: clip ? Clip.antiAlias : Clip.none,
      child: child,
    );
  }
}

/// 设置页分组面：liquid glass 分组（§5.8），实色面 + 自动内缩分隔线。
class AppGroup extends StatelessWidget {
  const AppGroup({super.key, required this.children, this.title});

  final List<Widget> children;
  final String? title;

  @override
  Widget build(BuildContext context) {
    return GlassGroupedSection(
      surfaceStyle: GlassSurfaceStyle.solid,
      dividerIndent: AppSpacing.lg,
      margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      header: title == null
          ? null
          : Padding(
              padding: const EdgeInsets.only(
                left: AppSpacing.xs,
                bottom: AppSpacing.sm,
              ),
              child: Text(
                title!.toUpperCase(),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: context.tokens.mutedForeground,
                ),
              ),
            ),
      children: children,
    );
  }
}
