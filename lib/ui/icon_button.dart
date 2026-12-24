import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:forui/forui.dart';

import 'icon.dart';
import 'style.dart';
import 'theme.dart';
import 'tokens.dart';

/// ui/IconButton：双体系图标按钮（Classic M3/V2 与 HyperOS 原生控件）。
/// - [subtle]：V2 页头 34×34 10pt 圆角轻底描边动作钮（新建分组 / 传输队列等）。
/// - [primary]：V2 主色调强调动作钮（页头 / 侧栏 `+` 新建主机，默认态使用 prominent）。
/// - [tinted]：柔和主色底实色图标钮（已完成传输分享等，避免外层套盒产生双层轮廓）。
class AppIconButton extends StatelessWidget {
  const AppIconButton({
    super.key,
    required this.icon,
    this.onPressed,
    this.color,
    this.size = 44,
    this.iconSize = AppIconSize.md,
    this.tooltip,
    this.subtle = false,
    this.primary = false,
    this.tinted = false,
  });

  final String icon;
  final VoidCallback? onPressed;
  final Color? color;
  final double size;
  final double iconSize;
  final String? tooltip;
  final bool subtle;
  final bool primary;
  final bool tinted;

  @override
  Widget build(BuildContext context) {
    // Forui 体系：原版 FButton.icon（primary / secondary / outline / ghost）。
    if (AppStyle.isForui(context)) {
      return ForuiThemeBridge(
        child: Builder(
          builder: (fCtx) {
            final fc = fCtx.theme.colors;
            final fVariant = primary
                ? FButtonVariant.primary
                : (tinted
                      ? FButtonVariant.secondary
                      : (subtle
                            ? FButtonVariant.outline
                            : FButtonVariant.ghost));
            final fSize = size <= 34
                ? FButtonSizeVariant.xs
                : ((primary || tinted || subtle || size <= 40)
                      ? FButtonSizeVariant.sm
                      : FButtonSizeVariant.md);
            final fg = primary
                ? fc.primaryForeground
                : (subtle ? fc.mutedForeground : fc.foreground);
            final resolvedIconSize =
                (primary || tinted || subtle) && iconSize == AppIconSize.md
                ? 17.0
                : iconSize;
            final btn = Center(
              widthFactor: 1,
              heightFactor: 1,
              child: FButton.icon(
                variant: fVariant,
                size: fSize,
                semanticsTooltip: tooltip,
                onPress: onPressed,
                child: AppIcon(
                  icon,
                  size: resolvedIconSize,
                  color: onPressed != null
                      ? fg
                      : fg.withValues(alpha: fc.disabledOpacity),
                  preserveColor: true,
                ),
              ),
            );
            return tooltip == null
                ? btn
                : Tooltip(message: tooltip!, child: btn);
          },
        ),
      );
    }
    // HyperOS 体系：原版 MiuixIconButton（圆形超椭圆按压态 + 库语义色）。
    if (AppStyle.isMiuix(context)) {
      final mc = MiuixTheme.of(context).colors;
      final bg = primary
          ? mc.primary
          : (tinted
                ? mc.tertiaryContainer
                : (subtle ? mc.secondaryVariant : null));
      final fg = primary
          ? mc.onPrimary
          : (subtle ? mc.onSurfaceVariantSummary : mc.onSurface);
      final minDim = (primary || tinted || subtle)
          ? (size < 38 ? size : 36.0)
          : (size < MiuixIconButtonDefaults.minWidth
                ? size
                : MiuixIconButtonDefaults.minWidth);
      final resolvedIconSize =
          (primary || tinted || subtle) && iconSize == AppIconSize.md
          ? 18.0
          : iconSize;
      final btn = Center(
        widthFactor: 1,
        heightFactor: 1,
        child: MiuixIconButton(
          onPressed: onPressed,
          enabled: onPressed != null,
          backgroundColor: bg,
          minWidth: minDim,
          minHeight: minDim,
          child: AppIcon(
            icon,
            size: resolvedIconSize,
            color: onPressed != null ? fg : mc.disabledOnSurface,
            preserveColor: true,
          ),
        ),
      );
      return tooltip == null ? btn : Tooltip(message: tooltip!, child: btn);
    }
    final t = context.tokens;
    if (AppStyle.isClassic(context)) {
      if (primary || tinted || subtle) {
        final boxSize = size < 38 ? size : 34.0;
        final bg = primary
            ? t.primarySolid
            : (tinted ? t.primaryContainer : t.muted);
        final fg = primary
            ? t.primaryForeground
            : (subtle ? t.mutedForeground : t.foreground);
        final side = primary
            ? BorderSide.none
            : BorderSide(
                color: tinted ? t.primary.withValues(alpha: 0.25) : t.border,
              );
        final resolvedIconSize = iconSize == AppIconSize.md ? 17.0 : iconSize;
        final btn = Material(
          color: bg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: side,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: SizedBox(
              width: boxSize,
              height: boxSize,
              child: Center(
                child: AppIcon(
                  icon,
                  size: resolvedIconSize,
                  color: fg,
                  preserveColor: true,
                ),
              ),
            ),
          ),
        );
        final decorated = primary && onPressed != null
            ? DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: t.primaryButtonShadow,
                ),
                child: btn,
              )
            : btn;
        return Center(
          widthFactor: 1,
          heightFactor: 1,
          child: tooltip == null
              ? decorated
              : Tooltip(message: tooltip!, child: decorated),
        );
      }
      return SizedBox(
        width: size,
        height: size,
        child: IconButton(
          onPressed: onPressed,
          tooltip: tooltip,
          iconSize: iconSize,
          color: t.mutedForeground,
          icon: AppIcon(
            icon,
            size: iconSize,
            color: t.mutedForeground,
            preserveColor: true,
          ),
        ),
      );
    }
    // 仅保留经典 Material 与 HyperOS 两套视觉体系。
    final boxSize = (primary || tinted || subtle)
        ? (size < 38 ? size : 34.0)
        : size;
    final bg = primary
        ? t.primarySolid
        : (tinted ? t.primaryContainer : t.muted);
    final fg = primary
        ? t.primaryForeground
        : (subtle ? t.mutedForeground : t.foreground);
    final side = primary
        ? BorderSide.none
        : BorderSide(
            color: tinted ? t.primary.withValues(alpha: 0.25) : t.border,
          );
    final resolvedIconSize = (primary || subtle) && iconSize == AppIconSize.md
        ? 17.0
        : iconSize;
    final btn = Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: side,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: SizedBox(
          width: boxSize,
          height: boxSize,
          child: Center(
            child: AppIcon(
              icon,
              size: resolvedIconSize,
              color: fg,
              preserveColor: true,
            ),
          ),
        ),
      ),
    );
    final decorated = primary && onPressed != null
        ? DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              boxShadow: t.primaryButtonShadow,
            ),
            child: btn,
          )
        : btn;
    final result = Center(widthFactor: 1, heightFactor: 1, child: decorated);
    return tooltip == null ? result : Tooltip(message: tooltip!, child: result);
  }
}
