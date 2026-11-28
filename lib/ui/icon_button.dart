import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'icon.dart';
import 'style.dart';
import 'tokens.dart';

/// ui/IconButton：liquid glass 图标按钮（透明态，触控目标 ≥44，§7.3）。
/// 导航/浮层上的玻璃控件用 GlassIconButton；transparent 态无持久玻璃层，
/// 可安全置于玻璃页头内（避免玻璃嵌套玻璃）。
class AppIconButton extends StatelessWidget {
  const AppIconButton({
    super.key,
    required this.icon,
    this.onPressed,
    this.color,
    this.size = 44,
    this.iconSize = AppIconSize.md,
    this.tooltip,
  });

  final String icon;
  final VoidCallback? onPressed;
  final Color? color;
  final double size;
  final double iconSize;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    if (AppStyle.isClassic(context)) {
      // 经典体系：M3 IconButton（状态层 + tonal 悬浮），触控目标 ≥ size。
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
    final button = GlassIconButton(
      icon: AppIcon(icon, size: iconSize),
      onPressed: onPressed,
      size: size,
      iconSize: iconSize,
      iconColor: color,
      semanticLabel: tooltip,
    );
    if (tooltip == null) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}
