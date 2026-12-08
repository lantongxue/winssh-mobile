import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'icon.dart';
import 'icon_button.dart';
import 'icons.dart';
import 'style.dart';
import 'surface.dart';
import 'tokens.dart';

/// ui/Sheet：双体系底部弹层（Classic 24pt 顶圆角 + 1px borderStrong + topGlow /
/// Glass 原生 GlassModalSheet 磨砂折射液态玻璃）。支持可选头部图标（leadingIcon / leading）
/// 与标题尾随徽标（titleTrailing）。
Future<T?> showAppSheet<T>(
  BuildContext context, {
  String? title,
  Widget? titleTrailing,
  String? leadingIcon,
  Color? leadingIconColor,
  Widget? leading,
  required Widget child,
  double maxHeightFraction = 0.85,
}) {
  Widget content(BuildContext sheetContext, {required bool isGlass}) {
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
    final headerPadding = isGlass
        // GlassModalSheet 顶部叠放 5pt 抓手且顶圆角 38pt：头部下移 18pt、左右 20/16pt，
        // 避让抓手并让关闭圆钮与超椭圆顶角同心对齐不贴边。
        ? const EdgeInsets.fromLTRB(20, 18, 16, 0)
        : const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.sm,
            0,
          );
    final bodyPadding = isGlass
        ? EdgeInsets.fromLTRB(18, title != null ? 14 : 22, 18, 18)
        : const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            AppSpacing.lg,
          );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (title != null)
          Padding(
            padding: headerPadding,
            child: Row(
              children: [
                if (headerLeading != null) ...[
                  headerLeading,
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(sheetContext).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (titleTrailing != null) ...[
                        const SizedBox(width: 8),
                        titleTrailing,
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                AppIconButton(
                  icon: AppIcons.x,
                  size: isGlass ? 32 : 36,
                  iconSize: AppIconSize.sm,
                  onPressed: () => Navigator.of(sheetContext).pop(),
                ),
              ],
            ),
          ),
        Flexible(
          child: Padding(padding: bodyPadding, child: child),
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
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * maxHeightFraction,
      ),
      barrierColor: t.scrim,
      backgroundColor: t.menuSurface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: t.borderStrong),
      ),
      builder: (sheetContext) {
        final keyboardInset = MediaQuery.viewInsetsOf(sheetContext).bottom;
        return DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: t.topGlow)),
          ),
          child: Padding(
            padding: EdgeInsets.only(bottom: keyboardInset),
            child: SafeArea(
              top: false,
              child: MediaQuery.removePadding(
                context: sheetContext,
                removeTop: true,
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
                    Flexible(child: content(sheetContext, isGlass: false)),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
  // 液态玻璃体系：原生磨砂折射 GlassModalSheet（design §7.1 / visual-v2 .modal-sheet）；
  // useRootNavigator: true 确保从 Tab 子栈弹出时覆盖底栏之上；
  // 注入 glassOverlaySettings 保障浮层在深浅色与各渲染档位下均有足量磨砂与体色不透明度。
  return GlassModalSheet.show<T>(
    context: context,
    useRootNavigator: true,
    detents: const {GlassSheetDetent.fitted},
    fullSize: maxHeightFraction,
    surfaceStyle: GlassSurfaceStyle.glass,
    settings: glassOverlaySettings(context),
    barrierColor: t.scrim,
    // 1. GlassModalSheet 为 Cupertino 基座，无 Material 祖先，透明 Material 兜底；
    // 2. 移除系统顶部/底部安全区 padding，避免内嵌 ListView 继承刘海/灵动岛高度造成头部下方大段留白；
    // 3. 跟随 viewInsets.bottom 抬升内容，确保弹层内联输入框不被软键盘遮挡。
    builder: (sheetContext) {
      final keyboardInset = MediaQuery.viewInsetsOf(sheetContext).bottom;
      return Material(
        type: MaterialType.transparency,
        child: MediaQuery.removePadding(
          context: sheetContext,
          removeTop: true,
          removeBottom: true,
          child: Padding(
            padding: EdgeInsets.only(bottom: keyboardInset),
            child: content(sheetContext, isGlass: true),
          ),
        ),
      );
    },
  );
}
