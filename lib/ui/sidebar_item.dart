import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:forui/forui.dart';

import 'icon.dart';
import 'style.dart';
import 'theme.dart';
import 'tokens.dart';

/// ui/SidebarItem：常规壳侧栏入口（§4.1 / §7.5）。
class SidebarItem extends StatelessWidget {
  const SidebarItem({
    super.key,
    required this.icon,
    required this.label,
    this.selected = false,
    this.badge,
    this.onTap,
    this.labelOpacity = 1,
    this.centered = false,
  });

  final String icon;
  final String label;
  final bool selected;
  final Widget? badge;
  final VoidCallback? onTap;

  /// 侧栏收放过渡中标签/徽章的淡出（FlClash labelOpacity 同式）；
  /// 行宽由壳层裁切，图标位置不动。
  final double labelOpacity;

  /// rail 态（侧栏收起）时图标居中、无水平 padding（§4.1）。
  final bool centered;

  @override
  Widget build(BuildContext context) {
    // Forui 体系：展开态用原版 FSidebarItem，收起 48pt rail 态用原版 FButton.icon。
    if (AppStyle.isForui(context)) {
      return ForuiThemeBridge(
        child: Builder(
          builder: (fCtx) {
            final fc = fCtx.theme.colors;
            if (centered) {
              return SizedBox(
                height: 48,
                child: Center(
                  child: FButton.icon(
                    variant: selected
                        ? FButtonVariant.secondary
                        : FButtonVariant.ghost,
                    size: FButtonSizeVariant.sm,
                    selected: selected,
                    semanticsLabel: label,
                    onPress: onTap,
                    child: AppIcon(
                      icon,
                      size: AppIconSize.md,
                      color: selected ? fc.foreground : fc.mutedForeground,
                    ),
                  ),
                ),
              );
            }
            return FSidebarItem(
              selected: selected,
              onPress: onTap,
              icon: AppIcon(
                icon,
                size: AppIconSize.md,
                color: selected ? fc.foreground : fc.mutedForeground,
              ),
              label: Opacity(
                opacity: labelOpacity,
                alwaysIncludeSemantics: true,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (badge != null) ...[
                      const SizedBox(width: AppSpacing.xs),
                      badge!,
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      );
    }
    if (AppStyle.isMiuix(context)) {
      final theme = MiuixTheme.of(context);
      final mc = theme.colors;
      final iconColor = selected ? mc.primary : mc.onSurfaceVariantSummary;
      return Semantics(
        button: true,
        selected: selected,
        label: label,
        child: MiuixPressable(
          onPressed: onTap,
          enabled: onTap != null,
          borderRadius: BorderRadius.circular(12),
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: selected ? mc.tertiaryContainer : Colors.transparent,
              shape: const MiuixSquircleBorder(cornerRadius: 12),
            ),
            child: SizedBox(
              height: 44,
              child: centered
                  ? Center(
                      child: AppIcon(
                        icon,
                        size: AppIconSize.md,
                        color: iconColor,
                      ),
                    )
                  : Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                      ),
                      child: Row(
                        children: [
                          AppIcon(icon, size: AppIconSize.md, color: iconColor),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            child: Opacity(
                              opacity: labelOpacity,
                              alwaysIncludeSemantics: true,
                              child: MiuixText(
                                label,
                                style: theme.textStyles.body2,
                                fontWeight: selected
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: selected
                                    ? mc.onTertiaryContainer
                                    : mc.onSurface,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          if (badge != null)
                            Opacity(opacity: labelOpacity, child: badge!),
                        ],
                      ),
                    ),
            ),
          ),
        ),
      );
    }
    final t = context.tokens;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? t.accent : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.md),
          splashColor: t.accent,
          highlightColor: t.accent,
          child: SizedBox(
            height: 44,
            child: centered
                ? Center(
                    child: AppIcon(
                      icon,
                      size: AppIconSize.md,
                      color: selected ? t.primary : t.mutedForeground,
                    ),
                  )
                : Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                    child: Row(
                      children: [
                        AppIcon(
                          icon,
                          size: AppIconSize.md,
                          color:
                              selected ? t.primary : t.mutedForeground,
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Opacity(
                            opacity: labelOpacity,
                            alwaysIncludeSemantics: true,
                            child: Text(
                              label,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: AppFontSize.body,
                                fontWeight: selected
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color:
                                    selected ? t.foreground : t.mutedForeground,
                              ),
                            ),
                          ),
                        ),
                        if (badge != null)
                          Opacity(opacity: labelOpacity, child: badge!),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
