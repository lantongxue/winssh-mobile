import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'icon_button.dart';
import 'icons.dart';
import 'style.dart';
import 'theme.dart';
import 'tokens.dart';

/// ui/AppHeader：双体系页头（Classic 现代极简 / Glass 液态玻璃），
/// 支持返回/自定义 leading、标题旁徽标（titleTrailing）、副标题前状态点（subtitleLeading）、
/// 居中标题（centerTitle）与 V2 底部 1px 细分隔线（bordered）。
class AppHeader extends StatelessWidget implements PreferredSizeWidget {
  const AppHeader({
    super.key,
    required this.title,
    this.titleTrailing,
    this.subtitle,
    this.subtitleLeading,
    this.actions = const [],
    this.leading,
    this.leadingWidth,
    this.showBack = false,
    this.large = false,
    this.centerTitle = false,
    this.bordered = false,
    this.backgroundColor,
    this.foregroundColor,
    this.onBack,
  });

  final String title;
  final Widget? titleTrailing;
  final String? subtitle;
  final Widget? subtitleLeading;
  final List<Widget> actions;
  final Widget? leading;
  final double? leadingWidth;
  final bool showBack;
  final bool large;
  final bool centerTitle;
  final bool bordered;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final VoidCallback? onBack;

  @override
  Size get preferredSize => Size.fromHeight(
    (subtitle != null ? 60 : (large ? 52 : kToolbarHeight)) +
        (bordered ? 1 : 0),
  );

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final fg = foregroundColor ?? t.foreground;
    final textTheme = Theme.of(context).textTheme;
    final titleText = Text(
      title,
      overflow: TextOverflow.ellipsis,
      style: (large ? textTheme.headlineSmall : textTheme.titleMedium)
          ?.copyWith(
            color: fg,
            fontSize: large ? 24 : 16,
            fontWeight: large ? FontWeight.w700 : FontWeight.w600,
            letterSpacing: large ? -0.55 : -0.2,
          ),
    );
    final titleRow = titleTrailing == null
        ? titleText
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: titleText),
              const SizedBox(width: AppSpacing.sm),
              titleTrailing!,
            ],
          );
    final subtitleWidget = subtitle == null
        ? null
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (subtitleLeading != null) ...[
                subtitleLeading!,
                const SizedBox(width: 5),
              ],
              Flexible(
                child: Text(
                  subtitle!,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(
                    fontSize: 11.5,
                    color: foregroundColor != null
                        ? fg.withValues(alpha: 0.72)
                        : t.mutedForeground,
                  ),
                ),
              ),
            ],
          );
    final titleColumn = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment:
          centerTitle ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        titleRow,
        if (subtitleWidget != null) ...[
          const SizedBox(height: 1),
          subtitleWidget,
        ],
      ],
    );
    final effectiveLeading =
        leading ??
        (showBack
            ? AppIconButton(
                icon: AppIcons.chevronLeft,
                color: fg,
                tooltip: 'common.back'.tr,
                // 页面都在嵌套导航栈内；pop 页面所在的最近 Navigator。
                onPressed:
                    onBack ?? () => Navigator.maybeOf(context)?.maybePop(),
              )
            : null);

    // 经典体系（V2 现代极简）：实色页头，二级页可开启底部 1px 细分隔线。
    final toolbarH = subtitle != null ? 60.0 : (large ? 52.0 : kToolbarHeight);
    if (AppStyle.isClassic(context)) {
      return AppBar(
        centerTitle: centerTitle,
        toolbarHeight: toolbarH,
        backgroundColor: backgroundColor ?? t.background,
        foregroundColor: fg,
        elevation: 0,
        scrolledUnderElevation: 0,
        automaticallyImplyLeading: false,
        leading: effectiveLeading,
        leadingWidth: leadingWidth,
        titleSpacing: effectiveLeading == null ? AppSpacing.lg : 4,
        title: titleColumn,
        actions: actions.isEmpty
            ? null
            : [...actions, const SizedBox(width: AppSpacing.sm)],
        bottom: bordered
            ? PreferredSize(
                preferredSize: const Size.fromHeight(1),
                child: Container(height: 1, color: t.border),
              )
            : null,
      );
    }

    // 玻璃体系：body 不滚到页头下方（extendBody:false），surfaceStyle 设为 transparent
    // 跳过全宽 scroll-under 高斯模糊，避免滚动时额外 GPU 着色器开销；
    // 二级页 bordered 补齐 1px 细分隔线。
    Widget bar = GlassAppBar(
      centerTitle: centerTitle,
      toolbarHeight: toolbarH,
      padding: EdgeInsets.symmetric(
        horizontal: effectiveLeading == null ? AppSpacing.lg : AppSpacing.md,
      ),
      surfaceStyle: GlassAppBarSurfaceStyle.transparent,
      backgroundColor: backgroundColor ?? const Color(0x00000000),
      backdropTint: backgroundColor,
      leading: effectiveLeading,
      title: titleColumn,
      actions: actions,
      bottom: bordered
          ? PreferredSize(
              preferredSize: const Size.fromHeight(1),
              child: Container(
                height: 1,
                color: backgroundColor != null &&
                        backgroundColor!.computeLuminance() < 0.5
                    ? const Color(0x1AFFFFFF)
                    : t.dividerHairline,
              ),
            )
          : null,
    );

    // 显式指定不同明暗的页头底色（如浅色主题下的恒深终端页头）：同步覆写 GlassTheme 与
    // CupertinoTheme 明暗，防止 GlassIconButton 画出浅色乳白玻璃托底导致白色图标不可见。
    if (backgroundColor != null) {
      final headerBrightness = backgroundColor!.computeLuminance() < 0.5
          ? Brightness.dark
          : Brightness.light;
      if (headerBrightness != GlassTheme.brightnessOf(context)) {
        final glassData = GlassTheme.maybeOf(context)?.data ?? buildGlassTheme();
        bar = GlassTheme(
          data: glassData.copyWith(brightness: headerBrightness),
          child: CupertinoTheme(
            data: CupertinoTheme.of(context).copyWith(
              brightness: headerBrightness,
            ),
            child: bar,
          ),
        );
      }
    }
    return bar;
  }
}
