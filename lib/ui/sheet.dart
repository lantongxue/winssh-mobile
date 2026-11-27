import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'icon_button.dart';
import 'icons.dart';
import 'tokens.dart';

/// ui/Sheet：liquid glass 弹层（GlassModalSheet，fitted 随内容高度）。
/// 实色面（solid）保证内容可读，弹簧物理 + 拖拽 dismiss，双端同一形态。
Future<T?> showAppSheet<T>(
  BuildContext context, {
  String? title,
  required Widget child,
  double maxHeightFraction = 0.85,
}) {
  return GlassModalSheet.show<T>(
    context: context,
    detents: const {GlassSheetDetent.fitted},
    surfaceStyle: GlassSurfaceStyle.solid,
    builder: (sheetContext) {
      final t = sheetContext.tokens;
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
                    color: t.mutedForeground,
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
