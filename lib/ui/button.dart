import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'feedback.dart';
import 'icon.dart';
import 'tokens.dart';

enum AppButtonVariant { primary, secondary, ghost, outline, danger }

enum AppButtonSize { sm, md }

/// ui/Button（§7.5）：primary / secondary / ghost / outline / danger，
/// sm / md，loading / disabled。liquid glass 设计语言：实色按钮井
/// （GlassContainer.card + solid），双端同一观感，token 驱动配色。
class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    this.icon,
    this.variant = AppButtonVariant.primary,
    this.size = AppButtonSize.md,
    this.loading = false,
    this.disabled = false,
    this.expanded = false,
    this.onPressed,
  });

  final String label;
  final String? icon;
  final AppButtonVariant variant;
  final AppButtonSize size;
  final bool loading;
  final bool disabled;
  final bool expanded;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final (bg, fg, border) = switch (variant) {
      AppButtonVariant.primary => (t.primary, t.primaryForeground, null),
      AppButtonVariant.secondary => (t.secondary, t.foreground, null),
      AppButtonVariant.ghost => (Colors.transparent, t.foreground, null),
      AppButtonVariant.outline => (Colors.transparent, t.foreground, t.input),
      AppButtonVariant.danger => (t.destructive, t.destructiveForeground, null),
    };
    final enabled = !disabled && !loading && onPressed != null;
    final height = size == AppButtonSize.md ? 44.0 : 36.0;
    final fontSize = size == AppButtonSize.md
        ? AppFontSize.body
        : AppFontSize.secondary;

    final child = Row(
      mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (loading)
          AppSpinner(size: 16, color: fg)
        else if (icon != null)
          AppIcon(icon!, size: AppIconSize.sm, color: fg),
        if (loading || icon != null) const SizedBox(width: AppSpacing.sm),
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w600,
              color: fg,
            ),
          ),
        ),
      ],
    );

    Widget surface = GlassContainer.card(
      surfaceStyle: GlassSurfaceStyle.solid,
      color: bg,
      height: height,
      width: expanded ? double.infinity : null,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
    if (border != null) {
      surface = Container(
        decoration: BoxDecoration(
          border: Border.all(color: border),
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        child: surface,
      );
    }

    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? onPressed : null,
          child: surface,
        ),
      ),
    );
  }
}
