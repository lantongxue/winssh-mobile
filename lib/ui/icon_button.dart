import 'package:flutter/material.dart';

import 'icon.dart';
import 'tokens.dart';

/// ui/IconButton：ghost 触摸态，触控目标 ≥44（§7.3）。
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
    final t = context.tokens;
    final fg = color ?? t.foreground;
    final button = Semantics(
      button: true,
      enabled: onPressed != null,
      label: tooltip,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(AppRadius.md),
          splashColor: t.accent,
          highlightColor: t.accent,
          child: SizedBox(
            width: size,
            height: size,
            child: Center(child: AppIcon(icon, size: iconSize, color: fg)),
          ),
        ),
      ),
    );
    if (tooltip == null) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}