import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'icon.dart';
import 'icon_button.dart';
import 'icons.dart';
import 'style.dart';
import 'surface.dart';
import 'tokens.dart';

/// ui/Sheet：双体系底部弹层（Classic 24pt 顶圆角 + 1px borderStrong + topGlow /
/// Glass 原生 GlassModalSheet 磨砂折射液态玻璃）。支持可选头部图标（leadingIcon / leading）。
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

  final t = context.tokens;
  // 经典体系（V2 现代极简）：24 顶圆角 + borderStrong 描边 + topGlow + drag handle。
  if (AppStyle.isClassic(context)) {
    return showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      barrierColor: t.scrim,
      backgroundColor: t.menuSurface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: t.borderStrong),
      ),
      builder: (sheetContext) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: t.topGlow)),
        ),
        child: SafeArea(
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
      ),
    );
  }
  // 液态玻璃体系：原生磨砂折射 GlassModalSheet（design §7.1 / visual-v2 .modal-sheet）；
  // useRootNavigator: true 确保从 Tab 子栈弹出时覆盖底栏之上；
  // 注入 glassOverlaySettings 保障浮层在深浅色与各渲染档位下均有足量磨砂与体色不透明度。
  return GlassModalSheet.show<T>(
    context: context,
    useRootNavigator: true,
    detents: const {GlassSheetDetent.fitted},
    surfaceStyle: GlassSurfaceStyle.glass,
    settings: glassOverlaySettings(context),
    barrierColor: t.scrim,
    // GlassModalSheet 为 Cupertino 基座，无 Material 祖先；透明 Material 兜底
    // 供弹层内 Material 控件（如在弹层内从液态玻璃切回经典体系时，退场帧里
    // AppListItem / AppIconButton 切至 ListTile / IconButton）正常渲染不抛断言。
    builder: (sheetContext) => Material(
      type: MaterialType.transparency,
      child: content(sheetContext),
    ),
  );
}
