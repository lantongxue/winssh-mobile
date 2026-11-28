import 'package:flutter/material.dart';

import 'style.dart';
import 'tokens.dart';

enum AppBadgeTone { success, warning, muted, destructive, primary }

/// ui/Badge：小胶囊标签。
class AppBadge extends StatelessWidget {
  const AppBadge({
    super.key,
    required this.label,
    this.tone = AppBadgeTone.muted,
  });

  final String label;
  final AppBadgeTone tone;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final color = switch (tone) {
      AppBadgeTone.success => t.success,
      AppBadgeTone.warning => t.warning,
      AppBadgeTone.muted => t.mutedForeground,
      AppBadgeTone.destructive => t.destructive,
      AppBadgeTone.primary => t.primary,
    };
    // 经典体系：M3 container 色对（实色容器底 + on-container 文本）。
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
          }
        : (color.withValues(alpha: 0.14), color);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.full),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: AppFontSize.caption,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}

/// ui/StatusDot：状态点，颜色渐变 200ms（§7.3）。
class AppStatusDot extends StatelessWidget {
  const AppStatusDot({super.key, required this.color, this.size = 8});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: AppMotion.of(context, AppMotion.normal),
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}
