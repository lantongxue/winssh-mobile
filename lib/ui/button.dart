import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'feedback.dart';
import 'icon.dart';
import 'style.dart';
import 'surface.dart';
import 'tokens.dart';

enum AppButtonVariant { primary, secondary, ghost, outline, danger }

enum AppButtonSize { sm, md }

/// ui/Button：liquid glass 原生按钮（GlassButton.custom）。variant→库 style：
/// primary/danger=prominent、secondary=filled、ghost/outline=transparent；
/// danger 以 tintColor 着系统红。配色/字体交库默认，surfaceStyle 随祖先
/// （实色卡/分组/弹层内自动 solid，页面上为原生玻璃），双端同一观感。
/// 形状显式用药丸形（库 GlassToggle.button 同款默认 LiquidRoundedSuperellipse）：
/// GlassButton.custom 默认 LiquidOval 只对方形图标钮成立，宽文本钮会渲染成椭圆。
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
    final t = context.tokens;
    final style = switch (variant) {
      AppButtonVariant.primary => GlassButtonStyle.prominent,
      AppButtonVariant.secondary => GlassButtonStyle.filled,
      AppButtonVariant.ghost => GlassButtonStyle.transparent,
      AppButtonVariant.outline => GlassButtonStyle.transparent,
      AppButtonVariant.danger => GlassButtonStyle.prominent,
    };
    // prominent（primary/danger）前景由库自动对比为白；spinner 不随 IconTheme，
    // 故强调态显式给白，其余交环境默认。
    final onAccent =
        variant == AppButtonVariant.primary ||
        variant == AppButtonVariant.danger;
    final contentFg = onAccent ? Colors.white : null;
    // 库对无 tint 的 prominent 玻璃一律取白前景（浅色下白字白底不可见）。
    // 主/危险钮显式注入系统 accent / 系统红 tint —— 与库对 solid prominent
    // 及对话框主操作的默认一致（accent 填充 + 亮度对比前景）。
    final tint = switch (variant) {
      AppButtonVariant.primary => t.primary,
      AppButtonVariant.danger => t.destructive,
      _ => null,
    };
    final enabled = !disabled && !loading && onPressed != null;
    final isMd = size == AppButtonSize.md;
    final height = isMd ? 44.0 : 34.0;
    final labelWidget = Text(
      label,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: isMd ? 14.5 : 13.0,
        fontWeight: FontWeight.w600,
      ),
    );

    final child = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: isMd ? AppSpacing.lg : AppSpacing.md,
      ),
      child: Row(
        mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (loading)
            AppSpinner(size: isMd ? 16 : 14, color: contentFg)
          else if (icon != null)
            AppIcon(icon!, size: isMd ? AppIconSize.sm : 15, color: contentFg),
          if (loading || icon != null)
            SizedBox(width: isMd ? AppSpacing.sm : 6),
          // 仅在 expanded（宽度有界）时用 Flexible，避免无界 Row 的非零 flex 断言。
          if (expanded) Flexible(child: labelWidget) else labelWidget,
        ],
      ),
    );

    final isSolid =
        InheritedGlassSurfaceStyle.maybeOf(context) == GlassSurfaceStyle.solid;
    final hasBarDefault = DefaultButtonSettings.of(context) != null;

    return GlassButton.custom(
      onTap: onPressed ?? () {},
      enabled: enabled,
      label: label,
      style: style,
      // 静态页底按钮（如编辑页删除钮、空态操作钮）跳过 BackdropFilter 实时模糊，
      // 页头内走 GlassAppBar.buttonSettings，实色卡内由 AppSolidScope 降 solid。
      settings: (isSolid || hasBarDefault)
          ? null
          : glassStaticControlSettings(context),
      // 大半径经 RRect 钳制到 height/2 → 完美药丸；100 与库胶囊控件默认一致。
      shape: const LiquidRoundedSuperellipse(borderRadius: 100),
      tintColor: tint,
      stretch: isMd ? 0.35 : 0.2,
      width: expanded ? double.infinity : null,
      height: height,
      child: child,
    );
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
      _ => FilledButton(
        onPressed: tap,
        style: buttonStyle,
        child: content,
      ),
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
          : TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: fg,
            ),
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
          if (loading || icon != null) SizedBox(width: isMd ? AppSpacing.sm : 6),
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
