import 'package:flutter/material.dart';

import 'feedback.dart';
import 'icon.dart';
import 'tokens.dart';

enum AppButtonVariant { primary, secondary, ghost, outline, danger }

enum AppButtonSize { sm, md }

/// ui/Button（§7.5）：primary / secondary / ghost / outline / danger，
/// sm / md，loading / disabled。双端同一自绘包壳。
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
      AppButtonVariant.outline => (
          Colors.transparent,
          t.foreground,
          t.input
        ),
      AppButtonVariant.danger => (
          t.destructive,
          t.destructiveForeground,
          null
        ),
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

    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: label,
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: InkWell(
            onTap: enabled ? onPressed : null,
            borderRadius: BorderRadius.circular(AppRadius.md),
            splashColor: fg.withValues(alpha: 0.08),
            highlightColor: fg.withValues(alpha: 0.05),
            child: Container(
              height: height,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: border == null ? null : Border.all(color: border),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}