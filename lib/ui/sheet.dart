import 'package:flutter/material.dart';

import 'icon_button.dart';
import 'icons.dart';
import 'tokens.dart';

/// ui/Sheet：手机弹层统一形态（顶部圆角 + 拖拽把手 + 可选标题）。
Future<T?> showAppSheet<T>(
  BuildContext context, {
  String? title,
  required Widget child,
  double maxHeightFraction = 0.85,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) {
      final t = sheetContext.tokens;
      final maxHeight =
          MediaQuery.sizeOf(sheetContext).height * maxHeightFraction;
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: AppSpacing.sm),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: t.border,
                borderRadius: BorderRadius.circular(AppRadius.full),
              ),
            ),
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
              )
            else
              const SizedBox(height: AppSpacing.sm),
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
        ),
      );
    },
  );
}