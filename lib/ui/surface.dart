import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'list_item.dart';
import 'style.dart';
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
    // 经典体系：实色 M3 卡片（16 圆角 + outlineVariant 边）。
    if (AppStyle.isClassic(context)) {
      final t = context.tokens;
      final r = radius < AppRadius.lg ? AppRadius.lg : radius;
      // Material 面（非 DecoratedBox）：内部 ListTile 的 ink 可正常渲染。
      return Material(
        color: color ?? t.card,
        clipBehavior: clip ? Clip.antiAlias : Clip.none,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(r),
          side: bordered ? BorderSide(color: t.border) : BorderSide.none,
        ),
        child: Padding(padding: padding, child: child),
      );
    }
    return GlassContainer.card(
      surfaceStyle: GlassSurfaceStyle.solid,
      padding: padding,
      color: color,
      clipBehavior: clip ? Clip.antiAlias : Clip.none,
      child: child,
    );
  }
}

/// 设置页分组面：liquid glass 分组（§5.8），实色面 + 内缩分隔线（库默认）。
class AppGroup extends StatelessWidget {
  const AppGroup({super.key, required this.children, this.title});

  final List<Widget> children;
  final String? title;

  /// 库默认为带 leading 的行插入的分隔线缩进
  /// （32 leading 槽 + 12 间隔 + 12 内容内缩）。
  static const double _leadingDividerIndent = 56;

  /// GlassGroupedSection 只在子级直接是 [GlassListTile] 时识别 leading，
  /// 并按库默认缩进（有 leading=56、无 leading=16）插入分隔线。
  /// [AppListItem] 包了一层，库看不到 leading，这里按同一默认规则自行插入。
  List<Widget> _withDividers() {
    if (children.length < 2) return children;
    final out = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      final child = children[i];
      out.add(child);
      if (i == children.length - 1) continue;
      if (child is GlassDivider || children[i + 1] is GlassDivider) continue;
      final hasLeading = child is AppListItem && child.leading != null;
      out.add(
        GlassDivider(
          indent: hasLeading ? _leadingDividerIndent : AppSpacing.lg,
          endIndent: AppSpacing.lg,
        ),
      );
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    // 经典体系：M3 分组卡（16 圆角实色面 + 内缩分隔线），标题为组外 label。
    if (AppStyle.isClassic(context)) {
      final t = context.tokens;
      final kids = <Widget>[];
      for (var i = 0; i < children.length; i++) {
        kids.add(children[i]);
        if (i == children.length - 1) continue;
        final hasLeading =
            children[i] is AppListItem &&
            (children[i] as AppListItem).leading != null;
        kids.add(
          Divider(
            height: 1,
            indent: hasLeading ? _leadingDividerIndent : AppSpacing.lg,
            endIndent: AppSpacing.lg,
            color: t.border,
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.only(
                  left: AppSpacing.lg,
                  bottom: AppSpacing.xs,
                ),
                child: Text(
                  title!,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: t.mutedForeground,
                  ),
                ),
              ),
            Material(
              color: t.card,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.lg),
                side: BorderSide(color: t.border),
              ),
              child: Column(children: kids),
            ),
          ],
        ),
      );
    }
    // 分组内外距、分隔线缩进、标题字体全部用库默认：
    // margin 16/6（iOS inset-grouped）、header secondaryLabel 13。
    // 页面不再叠加横向 padding（否则双倍内缩）。
    return GlassGroupedSection(
      surfaceStyle: GlassSurfaceStyle.solid,
      header: title == null ? null : Text(title!),
      children: _withDividers(),
    );
  }
}
