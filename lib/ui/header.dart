import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'icon_button.dart';
import 'icons.dart';
import 'style.dart';
import 'tokens.dart';

/// ui/AppHeader：liquid glass 页头（GlassAppBar），返回 + 标题/副标题 + 动作，
/// 双端同一形态。玻璃归导航层（§7.0）；终端页可传深色 background。
class AppHeader extends StatelessWidget implements PreferredSizeWidget {
  const AppHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    this.showBack = false,
    this.large = false,
    this.backgroundColor,
    this.foregroundColor,
    this.onBack,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final bool showBack;
  final bool large;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final VoidCallback? onBack;

  @override
  Size get preferredSize =>
      Size.fromHeight(subtitle != null ? 64 : kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final fg = foregroundColor ?? t.foreground;
    final textTheme = Theme.of(context).textTheme;
    final titleColumn = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          overflow: TextOverflow.ellipsis,
          style: (large ? textTheme.headlineSmall : textTheme.titleMedium)
              ?.copyWith(
                color: fg,
                fontWeight: large ? FontWeight.w700 : FontWeight.w600,
                letterSpacing: large ? -0.4 : -0.2,
              ),
        ),
        if (subtitle != null)
          Text(
            subtitle!,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodySmall?.copyWith(
              color: foregroundColor != null
                  ? fg.withValues(alpha: 0.72)
                  : t.mutedForeground,
            ),
          ),
      ],
    );
    final leading = showBack
        ? AppIconButton(
            icon: AppIcons.chevronLeft,
            color: fg,
            tooltip: 'common.back'.tr,
            onPressed: onBack ?? () => Navigator.maybeOf(context)?.maybePop(),
          )
        : null;
    // 经典体系：M3 实色页头（surface 底、无模糊、无 hairline）。
    if (AppStyle.isClassic(context)) {
      return AppBar(
        centerTitle: false,
        toolbarHeight: preferredSize.height,
        backgroundColor: backgroundColor ?? t.background,
        foregroundColor: fg,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: leading,
        title: titleColumn,
        actions: actions,
      );
    }
    return GlassAppBar(
      centerTitle: false,
      toolbarHeight: preferredSize.height,
      backgroundColor: backgroundColor ?? const Color(0x00000000),
      backdropTint: backgroundColor,
      leading: showBack
          ? AppIconButton(
              icon: AppIcons.chevronLeft,
              color: fg,
              tooltip: 'common.back'.tr,
              // 页面都在嵌套导航栈内；pop 页面所在的最近 Navigator。
              onPressed: onBack ?? () => Navigator.maybeOf(context)?.maybePop(),
            )
          : null,
      title: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            overflow: TextOverflow.ellipsis,
            style: (large ? textTheme.titleLarge : textTheme.titleMedium)
                ?.copyWith(color: fg),
          ),
          if (subtitle != null)
            Text(
              subtitle!,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(
                color: foregroundColor != null
                    ? fg.withValues(alpha: 0.7)
                    : t.mutedForeground,
              ),
            ),
        ],
      ),
      actions: actions,
    );
  }
}
