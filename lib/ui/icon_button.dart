import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'icon.dart';
import 'style.dart';
import 'tokens.dart';

/// ui/IconButton：双体系图标按钮（Classic M3/V2 subtle 胶囊 / Glass GlassIconButton）。
/// [subtle] 对应 V2 页头 34×34 10pt 圆角轻底描边动作钮（新建分组 / 传输队列等）。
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
  });

  final String icon;
  final VoidCallback? onPressed;
  final Color? color;
  final double size;
  final double iconSize;
  final String? tooltip;
  final bool subtle;

  @override
  Widget build(BuildContext context) {
    if (AppStyle.isClassic(context)) {
      if (subtle) {
        final t = context.tokens;
        final boxSize = size < 38 ? size : 34.0;
        final btn = Material(
          color: t.muted,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: t.border),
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
                  size: iconSize == AppIconSize.md ? 17 : iconSize,
                  color: color ?? t.mutedForeground,
                ),
              ),
            ),
          ),
        );
        return Center(
          child: tooltip == null ? btn : Tooltip(message: tooltip!, child: btn),
        );
      }
      return SizedBox(
        width: size,
        height: size,
        child: IconButton(
          onPressed: onPressed,
          tooltip: tooltip,
          iconSize: iconSize,
          color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
          icon: AppIcon(icon, size: iconSize),
        ),
      );
    }
    final glassSize = subtle ? 36.0 : size;
    final button = Center(
      child: GlassIconButton(
        icon: AppIcon(icon, size: subtle ? 17 : iconSize),
        onPressed: onPressed,
        size: glassSize,
        iconSize: subtle ? 17 : iconSize,
        iconColor: color,
        semanticLabel: tooltip,
      ),
    );
    if (tooltip == null) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}
