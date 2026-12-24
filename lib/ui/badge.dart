import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:forui/forui.dart';

import 'style.dart';
import 'theme.dart';
import 'tokens.dart';

enum AppBadgeTone {
  success,
  warning,
  muted,
  destructive,
  primary,
  teal,
  magenta,
  coral,
  sky,
}

/// ui/Badge：小胶囊标签。
class AppBadge extends StatelessWidget {
  const AppBadge({
    super.key,
    required this.label,
    this.tone = AppBadgeTone.muted,
    this.monospace = false,
  });

  final String label;
  final AppBadgeTone tone;
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    // Forui 体系：原版 FBadge 胶囊（primary / secondary / outline / destructive + 语义微着）。
    if (AppStyle.isForui(context)) {
      final fVariant = switch (tone) {
        AppBadgeTone.primary => FBadgeVariant.primary,
        AppBadgeTone.destructive => FBadgeVariant.destructive,
        AppBadgeTone.muted => FBadgeVariant.secondary,
        _ => FBadgeVariant.outline,
      };
      final customColors = switch (tone) {
        AppBadgeTone.success => (t.successContainer, t.onSuccessContainer),
        AppBadgeTone.warning => (t.warningContainer, t.onWarningContainer),
        AppBadgeTone.teal => (t.tealSoft, t.teal),
        AppBadgeTone.magenta => (t.magentaSoft, t.magenta),
        AppBadgeTone.coral => (t.coralSoft, t.coral),
        AppBadgeTone.sky => (t.skySoft, t.sky),
        _ => null,
      };
      return ForuiThemeBridge(
        child: FBadge(
          variant: fVariant,
          style: FBadgeStyleDelta.delta(
            padding: EdgeInsetsGeometryDelta.value(
              const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            ),
            decoration: customColors == null
                ? null
                : DecorationDelta.shapeDelta(
                    color: customColors.$1,
                    shape: const RoundedSuperellipseBorder(
                      borderRadius: BorderRadius.all(Radius.circular(100)),
                    ),
                  ),
            labelTextStyle: TextStyleDelta.delta(
              fontFamily: monospace ? 'JetBrains Mono' : null,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: customColors?.$2,
            ),
          ),
          child: Text(label),
        ),
      );
    }
    // HyperOS 体系：原版 MiuixBadge 胶囊（无描边，遵循 MiuixColors 语义色）。
    if (AppStyle.isMiuix(context)) {
      final mc = MiuixTheme.of(context).colors;
      final (bg, fg) = switch (tone) {
        AppBadgeTone.primary => (mc.tertiaryContainer, mc.onTertiaryContainer),
        AppBadgeTone.destructive => (mc.errorContainer, mc.error),
        AppBadgeTone.muted => (mc.secondaryVariant, mc.onSurfaceVariantSummary),
        AppBadgeTone.success => (t.successContainer, t.onSuccessContainer),
        AppBadgeTone.warning => (t.warningContainer, t.onWarningContainer),
        AppBadgeTone.teal => (t.tealSoft, t.teal),
        AppBadgeTone.magenta => (t.magentaSoft, t.magenta),
        AppBadgeTone.coral => (t.coralSoft, t.coral),
        AppBadgeTone.sky => (t.skySoft, t.sky),
      };
      return MiuixBadge(
        containerColor: bg,
        contentColor: fg,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: monospace ? 'JetBrains Mono' : null,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: fg,
              height: 1.1,
            ),
          ),
        ),
      );
    }
    final color = switch (tone) {
      AppBadgeTone.success => t.success,
      AppBadgeTone.warning => t.warning,
      AppBadgeTone.muted => t.mutedForeground,
      AppBadgeTone.destructive => t.destructive,
      AppBadgeTone.primary => t.primary,
      AppBadgeTone.teal => t.teal,
      AppBadgeTone.magenta => t.magenta,
      AppBadgeTone.coral => t.coral,
      AppBadgeTone.sky => t.sky,
    };
    final (bg, fg) = AppStyle.isClassic(context)
        ? switch (tone) {
            AppBadgeTone.success => (t.successContainer, t.onSuccessContainer),
            AppBadgeTone.warning => (t.warningContainer, t.onWarningContainer),
            AppBadgeTone.muted => (t.muted, t.mutedForeground),
            AppBadgeTone.destructive => (
              t.destructiveContainer,
              t.onDestructiveContainer,
            ),
            AppBadgeTone.primary => (t.primaryContainer, t.onPrimaryContainer),
            AppBadgeTone.teal => (t.teal.withValues(alpha: 0.14), t.teal),
            AppBadgeTone.magenta => (
              t.magenta.withValues(alpha: 0.15),
              t.magenta,
            ),
            AppBadgeTone.coral => (t.coral.withValues(alpha: 0.14), t.coral),
            AppBadgeTone.sky => (t.sky.withValues(alpha: 0.14), t.sky),
          }
        : (color.withValues(alpha: 0.14), color);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.full),
        border: tone == AppBadgeTone.muted
            ? Border.all(color: t.border)
            : null,
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: monospace ? 'JetBrains Mono' : null,
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: fg,
          height: 1.1,
        ),
      ),
    );
  }
}

/// ui/StatusDot：状态点，颜色渐变 200ms（§7.3）；可选 [glow] 柔光外环（V2）。
class AppStatusDot extends StatelessWidget {
  const AppStatusDot({
    super.key,
    required this.color,
    this.size = 8,
    this.glow = false,
  });

  final Color color;
  final double size;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: AppMotion.of(context, AppMotion.normal),
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        boxShadow: glow
            ? [
                BoxShadow(
                  color: color.withValues(alpha: 0.32),
                  spreadRadius: 3,
                ),
              ]
            : null,
      ),
    );
  }
}
