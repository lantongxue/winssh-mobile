import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'icon_button.dart';
import 'icons.dart';
import 'style.dart';
import 'tokens.dart';

/// ui/Sheet：liquid glass 弹层（GlassModalSheet，fitted 随内容高度）。
/// 实色面（solid）保证内容可读，弹簧物理 + 拖拽 dismiss，双端同一形态。
Future<T?> showAppSheet<T>(
  BuildContext context, {
  String? title,
  required Widget child,
  double maxHeightFraction = 0.85,
}) {
  Widget content(BuildContext sheetContext) => Column(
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
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(sheetContext).textTheme.titleMedium,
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
  // 经典体系：M3 bottom sheet（28 顶圆角 + drag handle，surfaceContainerLow）。
  if (AppStyle.isClassic(context)) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadius.xxl),
        ),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: AppSpacing.md),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: context.tokens.mutedForeground.withValues(alpha: 0.4),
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
    builder: (sheetContext) {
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
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(sheetContext).textTheme.titleMedium,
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
    },
  );
}
