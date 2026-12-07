import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'icon.dart';
import 'icon_button.dart';
import 'icons.dart';
import 'style.dart';
import 'tokens.dart';

/// ui/Sheet：双体系底部弹层（Classic 24pt 顶圆角 + 1px 描边 + drag handle /
/// Glass GlassModalSheet solid）。支持可选头部图标（leadingIcon / leading）。
Future<T?> showAppSheet<T>(
  BuildContext context, {
  String? title,
  String? leadingIcon,
  Color? leadingIconColor,
  Widget? leading,
  required Widget child,
  double maxHeightFraction = 0.85,
}) {
  Widget content(BuildContext sheetContext) {
    final t = sheetContext.tokens;
    final headerLeading =
        leading ??
        (leadingIcon != null
            ? AppIcon(
                leadingIcon,
                size: 18,
                color: leadingIconColor ?? t.primary,
              )
            : null);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.sm,
              0,
            ),
            child: Row(
              children: [
                if (headerLeading != null) ...[
                  headerLeading,
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Text(
                    title,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(sheetContext).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                AppIconButton(
                  icon: AppIcons.x,
                  size: 36,
                  iconSize: AppIconSize.sm,
                  onPressed: () => Navigator.of(sheetContext).pop(),
                ),
              ],
            ),
          ),
        Flexible(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            child: child,
          ),
        ),
      ],
    );
  }

  // 经典体系（V2 现代极简）：24 顶圆角 + 顶边 1px 描边 + drag handle。
  if (AppStyle.isClassic(context)) {
    final t = context.tokens;
    return showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: t.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: t.border),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: t.mutedForeground.withValues(alpha: 0.38),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Flexible(child: content(sheetContext)),
          ],
        ),
      ),
    );
  }
  return GlassModalSheet.show<T>(
    context: context,
    detents: const {GlassSheetDetent.fitted},
    surfaceStyle: GlassSurfaceStyle.solid,
    builder: content,
  );
}
