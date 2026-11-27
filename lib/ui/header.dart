import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'icon_button.dart';
import 'icons.dart';
import 'tokens.dart';

/// ui/AppHeader：统一页头（返回 + 标题/副标题 + 动作），双端同一形态。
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
    return Material(
      color: backgroundColor ?? t.background,
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: preferredSize.height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            child: Row(
              children: [
                if (showBack)
                  AppIconButton(
                    icon: AppIcons.chevronLeft,
                    color: fg,
                    tooltip: 'common.back'.tr,
                    // 页面都在嵌套导航栈内（各 tab / 内容栏）；Get.back()
                    // 默认作用于根栈会落空，必须 pop 页面所在的最近 Navigator。
                    onPressed: onBack ??
                        () => Navigator.maybeOf(context)?.maybePop(),
                  ),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      left: showBack ? AppSpacing.xs : AppSpacing.sm,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          overflow: TextOverflow.ellipsis,
                          style: (large
                                  ? textTheme.titleLarge
                                  : textTheme.titleMedium)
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
                  ),
                ),
                ...actions,
              ],
            ),
          ),
        ),
      ),
    );
  }
}