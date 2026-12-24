import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import 'feedback.dart';
import 'icon.dart';
import 'style.dart';
import 'tokens.dart';

enum AppButtonVariant { primary, secondary, ghost, outline, danger }

enum AppButtonSize { sm, md }

/// ui/Button：双体系按钮。经典走 Material 3，HyperOS 走 Miuix 原生控件。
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
    this.pill = false,
    this.onPressed,
  });

  final String label;
  final String? icon;
  final AppButtonVariant variant;
  final AppButtonSize size;
  final bool loading;
  final bool disabled;
  final bool expanded;
  final bool pill;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    if (AppStyle.isMiuix(context)) return _miuix(context);
    if (AppStyle.isClassic(context)) return _classic(context);
    // 视觉设置被限制为经典与 HyperOS 两套，未知值也安全回退经典。
    return _classic(context);
  }

  /// 经典体系（V2 现代极简）：圆角 11pt 精密按钮、次按钮细描边、危险按钮柔和红底。
  Widget _classic(BuildContext context) {
    final t = context.tokens;
    final enabled = !disabled && !loading && onPressed != null;
    final height = size == AppButtonSize.md ? 42.0 : 32.0;
    final radius = pill ? 99.0 : (size == AppButtonSize.md ? 11.0 : 9.0);
    final (bg, fg, side) = switch (variant) {
      AppButtonVariant.primary => (t.primarySolid, t.primaryForeground, null),
      AppButtonVariant.secondary => (
        t.secondaryContainer,
        t.onSecondaryContainer,
        BorderSide(color: t.border),
      ),
      AppButtonVariant.ghost => (Colors.transparent, t.primary, null),
      AppButtonVariant.outline => (
        Colors.transparent,
        t.foreground,
        BorderSide(color: t.border),
      ),
      AppButtonVariant.danger => (
        t.destructiveContainer,
        t.onDestructiveContainer,
        BorderSide(color: t.destructive.withValues(alpha: 0.30)),
      ),
    };
    final content = Row(
      mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (loading)
          AppSpinner(size: 16, color: fg)
        else if (icon != null)
          AppIcon(icon!, size: AppIconSize.sm, color: fg),
        if (loading || icon != null) const SizedBox(width: AppSpacing.sm),
        if (expanded)
          Flexible(child: Text(label, overflow: TextOverflow.ellipsis))
        else
          Text(label, overflow: TextOverflow.ellipsis),
      ],
    );
    final buttonStyle = ButtonStyle(
      backgroundColor: WidgetStatePropertyAll(bg),
      foregroundColor: WidgetStatePropertyAll(fg),
      overlayColor: WidgetStatePropertyAll(fg.withValues(alpha: 0.08)),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
      ),
      side: side != null ? WidgetStatePropertyAll(side) : null,
      minimumSize: WidgetStatePropertyAll(Size(0, height)),
      maximumSize: WidgetStatePropertyAll(Size(double.infinity, height)),
      padding: WidgetStatePropertyAll(
        EdgeInsets.symmetric(
          horizontal: size == AppButtonSize.md ? AppSpacing.lg : AppSpacing.md,
        ),
      ),
      textStyle: WidgetStatePropertyAll(
        TextStyle(
          fontSize: size == AppButtonSize.md ? 14 : 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    final tap = enabled ? onPressed : null;
    final button = switch (variant) {
      AppButtonVariant.ghost => TextButton(
        onPressed: tap,
        style: buttonStyle,
        child: content,
      ),
      AppButtonVariant.outline => OutlinedButton(
        onPressed: tap,
        style: buttonStyle,
        child: content,
      ),
      _ => FilledButton(onPressed: tap, style: buttonStyle, child: content),
    };
    final styled = variant == AppButtonVariant.primary && enabled
        ? DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              boxShadow: t.primaryButtonShadow,
            ),
            child: button,
          )
        : button;
    return expanded
        ? SizedBox(width: double.infinity, height: height, child: styled)
        : styled;
  }

  /// HyperOS 体系：原版 MiuixButton（超椭圆圆角 + MiuixPressable 按压反馈 + 库色表）。
  Widget _miuix(BuildContext context) {
    final mc = MiuixTheme.of(context).colors;
    final enabled = !disabled && !loading && onPressed != null;
    final isMd = size == AppButtonSize.md;
    final cornerRadius = pill
        ? 99.0
        : (isMd ? MiuixButtonDefaults.cornerRadius : 12.0);
    final colors = switch (variant) {
      AppButtonVariant.primary => MiuixButtonDefaults.buttonColorsPrimary(
        context,
      ),
      AppButtonVariant.secondary => MiuixButtonDefaults.buttonColors(context),
      AppButtonVariant.danger => MiuixButtonColors(
        color: mc.error,
        disabledColor: mc.error.withValues(alpha: 0.5),
        contentColor: mc.onError,
        disabledContentColor: mc.onError.withValues(alpha: 0.5),
      ),
      AppButtonVariant.ghost => MiuixButtonColors(
        color: Colors.transparent,
        disabledColor: Colors.transparent,
        contentColor: mc.primary,
        disabledContentColor: mc.disabledOnSurface,
      ),
      AppButtonVariant.outline => MiuixButtonColors(
        color: Colors.transparent,
        disabledColor: Colors.transparent,
        contentColor: mc.onSurface,
        disabledContentColor: mc.disabledOnSurface,
      ),
    };
    final fg = enabled ? colors.contentColor : colors.disabledContentColor;
    final labelWidget = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: isMd
          ? null
          : TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: fg),
    );
    Widget button = MiuixButton(
      onPressed: enabled ? onPressed : null,
      enabled: enabled,
      cornerRadius: cornerRadius,
      minWidth: isMd ? MiuixButtonDefaults.minWidth : 44,
      minHeight: isMd ? MiuixButtonDefaults.minHeight : 34,
      insideMargin: isMd
          ? const EdgeInsets.symmetric(horizontal: 16, vertical: 11)
          : const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      colors: colors,
      child: Row(
        mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (loading)
            AppSpinner(size: isMd ? 16 : 14, color: fg)
          else if (icon != null)
            AppIcon(icon!, size: isMd ? AppIconSize.sm : 15, color: fg),
          if (loading || icon != null)
            SizedBox(width: isMd ? AppSpacing.sm : 6),
          if (expanded) Flexible(child: labelWidget) else labelWidget,
        ],
      ),
    );
    if (variant == AppButtonVariant.outline) {
      button = DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: ShapeDecoration(
          shape: MiuixSquircleBorder(
            cornerRadius: cornerRadius,
            side: BorderSide(color: mc.outline),
          ),
        ),
        child: button,
      );
    }
    return expanded ? SizedBox(width: double.infinity, child: button) : button;
  }
}
