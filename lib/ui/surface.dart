import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:forui/forui.dart';

import 'list_item.dart';
import 'style.dart';
import 'theme.dart';
import 'tokens.dart';

/// 保留一个轻量作用域，兼容调用方并让卡片控件直接使用默认 Material 样式。
class AppSolidScope extends StatelessWidget {
  const AppSolidScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// ui/Surface / Card：内容卡（§7.5）。
/// 内容卡使用实色面，密集内容保持清晰层次。[color] 非空时作 tint。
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
    // Forui 体系：原版 FCard（14px 超椭圆圆角 + 1px colors.border 描边 + FStyle.shadow 轻影）。
    if (AppStyle.isForui(context)) {
      return ForuiThemeBridge(
        child: Builder(
          builder: (fCtx) {
            final theme = fCtx.theme;
            final fc = theme.colors;
            final shadows = context.tokens.cardShadow;
            final card = FCard(
              clipBehavior: clip ? Clip.antiAlias : Clip.none,
              style: FCardStyleDelta.delta(
                decoration: DecorationDelta.value(
                  ShapeDecoration(
                    color: color ?? fc.card,
                    shadows: shadows,
                    shape: RoundedSuperellipseBorder(
                      borderRadius: BorderRadius.circular(radius),
                      side: bordered
                          ? BorderSide(
                              color: fc.border,
                              width: theme.style.borderWidth,
                            )
                          : BorderSide.none,
                    ),
                  ),
                ),
              ),
              child: Padding(padding: padding, child: child),
            );
            return card;
          },
        ),
      );
    }
    // HyperOS 体系：原版 MiuixCard（超椭圆圆角 + surfaceContainer 实色面，无描边无投影）。
    if (AppStyle.isMiuix(context)) {
      final mc = MiuixTheme.of(context).colors;
      final r = radius < MiuixCardDefaults.cornerRadius
          ? MiuixCardDefaults.cornerRadius
          : radius;
      return MiuixCard(
        cornerRadius: r,
        insideMargin: padding,
        colors: color == null
            ? null
            : MiuixCardColors(
                color: color!,
                contentColor: mc.onSurfaceContainer,
              ),
        child: child,
      );
    }
    final t = context.tokens;
    final r = radius < AppRadius.lg ? AppRadius.lg : radius;
    // 经典体系（V2 现代极简）：16 圆角实色卡 + 1px 描边 + 顶部微高光（浅色附轻柔陶瓷投影）。
    if (AppStyle.isClassic(context)) {
      final surface = Material(
        color: color ?? t.card,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(r),
          side: bordered ? BorderSide(color: t.cardBorder) : BorderSide.none,
        ),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: bordered
              ? BoxDecoration(
                  border: Border(top: BorderSide(color: t.topGlow)),
                )
              : const BoxDecoration(),
          child: Padding(padding: padding, child: child),
        ),
      );
      final shadows = t.cardShadow;
      if (shadows == null) return surface;
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(r),
          boxShadow: shadows,
        ),
        child: surface,
      );
    }
    return Material(
      color: color ?? t.card,
      clipBehavior: clip ? Clip.antiAlias : Clip.none,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(r),
        side: bordered ? BorderSide(color: t.cardBorder) : BorderSide.none,
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

/// 设置页分组面：实色分组（§5.8），带内缩分隔线。
class AppGroup extends StatelessWidget {
  const AppGroup({super.key, required this.children, this.title});

  final List<Widget> children;
  final String? title;

  static const double _leadingDividerIndent = 56;

  @override
  Widget build(BuildContext context) {
    // Forui 体系：原版 FCard 分组容器 + 紧贴 1px FDivider + Forui 分组标签。
    if (AppStyle.isForui(context)) {
      return ForuiThemeBridge(
        child: Builder(
          builder: (fCtx) {
            final theme = fCtx.theme;
            final fc = theme.colors;
            final kids = <Widget>[];
            for (var i = 0; i < children.length; i++) {
              kids.add(children[i]);
              if (i == children.length - 1) continue;
              final hasLeading =
                  children[i] is AppListItem &&
                  (children[i] as AppListItem).leading != null;
              kids.add(
                Padding(
                  padding: EdgeInsets.only(left: hasLeading ? 53 : 15),
                  child: FDivider(
                    style: FDividerStyleDelta.delta(
                      color: fc.border,
                      padding: EdgeInsetsGeometryDelta.value(EdgeInsets.zero),
                    ),
                  ),
                ),
              );
            }
            return Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: 6,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (title != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 4, bottom: 7, top: 4),
                      child: Text(
                        title!,
                        style: theme.typography.body.xs.copyWith(
                          color: fc.mutedForeground,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  FCard(
                    clipBehavior: Clip.antiAlias,
                    child: AppListCardScope(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: kids,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      );
    }
    // HyperOS 体系：原版 MiuixSmallTitle + MiuixCard + MiuixHorizontalDivider（miuix 标准分组卡片）。
    if (AppStyle.isMiuix(context)) {
      final kids = <Widget>[];
      for (var i = 0; i < children.length; i++) {
        kids.add(children[i]);
        if (i == children.length - 1) continue;
        final hasLeading =
            children[i] is AppListItem &&
            (children[i] as AppListItem).leading != null;
        kids.add(
          Padding(
            padding: EdgeInsets.only(
              left: hasLeading ? _leadingDividerIndent : AppSpacing.lg,
              right: AppSpacing.lg,
            ),
            child: const MiuixHorizontalDivider(),
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null) MiuixSmallTitle(title!),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: ClipPath(
              // MiuixCard 的背景使用超椭圆，但默认不会裁剪子内容。
              // 分组行的 hover 遮罩由子组件绘制，需要在卡片边界内裁剪，
              // 否则浅色模式下会在圆角处露出矩形边缘。
              clipper: ShapeBorderClipper(
                shape: const MiuixSquircleBorder(cornerRadius: 16),
              ),
              child: MiuixCard(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: kids,
                ),
              ),
            ),
          ),
        ],
      );
    }
    // 经典体系（V2 现代极简）：16 圆角实色分组卡 + 轻细内分隔线 + 浅色陶瓷投影。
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
            color: t.dividerHairline,
          ),
        );
      }
      final card = Material(
        color: t.card,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: BorderSide(color: t.cardBorder),
        ),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: t.topGlow)),
          ),
          child: Column(children: kids),
        ),
      );
      final shadows = t.cardShadow;
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: 6,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 7, top: 4),
                child: Text(
                  title!,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: t.mutedForeground,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            if (shadows != null)
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  boxShadow: shadows,
                ),
                child: card,
              )
            else
              card,
          ],
        ),
      );
    }
    return const SizedBox.shrink();
  }
}
