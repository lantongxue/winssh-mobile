import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'icon.dart';
import 'icon_button.dart';
import 'icons.dart';
import 'style.dart';
import 'surface.dart';
import 'tokens.dart';

/// ui/Sheet：双体系自适应弹层（手机底部弹层 ↔ 平板居中浮层 formSheet）。
///
/// - 手机紧凑壳（`< 600dp`）：
///   - Classic：24pt 顶圆角 + 1px borderStrong + topGlow + 顶部抓手；
///   - Glass：原生 `GlassModalSheet` 磨砂折射液态玻璃底部抽屉。
/// - 平板宽屏（`>= 600dp`）：
///   - 切换为居中悬浮卡片（类 iPadOS formSheet），约束最大宽度（默认 [maxWidth] = 520pt）
///     与四边安全边距，避免在横屏平板上横向铺满全屏造成键值对断裂和底部按钮裁切；
///   - Classic：22pt 全圆角 + `menuSurface` + `borderStrong` + `topGlow` + `menuShadow`；
///   - Glass：28pt 超椭圆满磨砂 `GlassContainer`（与 `showAppDialog` 光学一致）。
///
/// 支持可选头部图标（`leadingIcon` / `leading`）与标题尾随徽标（`titleTrailing`）。
Future<T?> showAppSheet<T>(
  BuildContext context, {
  String? title,
  Widget? titleTrailing,
  String? leadingIcon,
  Color? leadingIconColor,
  Widget? leading,
  required Widget child,
  double maxHeightFraction = 0.85,
  double maxWidth = 520,
}) {
  Widget content(
    BuildContext sheetContext, {
    required bool isGlass,
    required bool isRegular,
  }) {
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
    final headerPadding = isRegular
        ? const EdgeInsets.fromLTRB(20, 14, 12, 12)
        : (isGlass
              // GlassModalSheet 顶部叠放 5pt 抓手且顶圆角 38pt：头部下移 18pt、左右 20/16pt，
              // 避让抓手并让关闭圆钮与超椭圆顶角同心对齐不贴边。
              ? const EdgeInsets.fromLTRB(20, 18, 16, 0)
              : const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.md,
                  AppSpacing.sm,
                  0,
                ));
    final bodyPadding = isRegular
        ? EdgeInsets.fromLTRB(20, title != null ? 14 : 20, 20, 18)
        : (isGlass
              ? EdgeInsets.fromLTRB(18, title != null ? 14 : 22, 18, 18)
              : const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.md,
                  AppSpacing.lg,
                  AppSpacing.lg,
                ));
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (title != null) ...[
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
          if (isRegular) Divider(height: 1, color: t.dividerHairline),
        ],
        Flexible(
          child: Padding(padding: bodyPadding, child: child),
        ),
      ],
    );
  }

  final t = context.tokens;
  final isRegular = MediaQuery.sizeOf(context).width >= AppBreakpoints.regular;

  // 平板 / 宽屏形态：居中悬浮卡片（Classic 实色浮层 / Glass 满磨砂超椭圆托盘），
  // 约束宽度与四周留白，无底部抽屉抓手，随软键盘自动抬升。
  if (isRegular) {
    final duration = AppMotion.of(context, AppMotion.normal);
    final dismissLabel =
        Localizations.of<MaterialLocalizations>(
          context,
          MaterialLocalizations,
        )?.modalBarrierDismissLabel ??
        'Dismiss';
    return showGeneralDialog<T>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: dismissLabel,
      barrierColor: t.scrim,
      transitionDuration: duration,
      transitionBuilder: (ctx, animation, secondaryAnimation, modalChild) {
        if (duration == Duration.zero) return modalChild;
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
            child: modalChild,
          ),
        );
      },
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        final dt = dialogContext.tokens;
        final isClassic = AppStyle.isClassic(dialogContext);
        final screen = MediaQuery.sizeOf(dialogContext);
        final safe = MediaQuery.paddingOf(dialogContext);
        final keyboardInset = MediaQuery.viewInsetsOf(dialogContext).bottom;
        final availH = math.max(
          200.0,
          screen.height - safe.vertical - keyboardInset - 40,
        );
        final sheetMaxH = math.min(
          availH,
          screen.height * math.max(maxHeightFraction, 0.90),
        );
        final sheetMaxW = math.min(
          maxWidth,
          math.max(280.0, screen.width - safe.horizontal - 48),
        );

        final inner = MediaQuery.removePadding(
          context: dialogContext,
          removeTop: true,
          removeBottom: true,
          child: content(
            dialogContext,
            isGlass: !isClassic,
            isRegular: true,
          ),
        );

        final Widget card;
        if (isClassic) {
          card = DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              boxShadow: dt.menuShadow,
            ),
            child: Material(
              color: dt.menuSurface,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
                side: BorderSide(color: dt.borderStrong),
              ),
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: dt.topGlow)),
                ),
                child: inner,
              ),
            ),
          );
        } else {
          card = RepaintBoundary(
            child: GlassContainer(
              useOwnLayer: true,
              quality: GlassQuality.premium,
              settings: glassOverlaySettings(dialogContext),
              shape: const LiquidRoundedSuperellipse(borderRadius: 28),
              child: Material(
                type: MaterialType.transparency,
                child: inner,
              ),
            ),
          );
        }

        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          shadowColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          insetPadding: EdgeInsets.fromLTRB(
            24 + safe.left,
            20 + safe.top,
            24 + safe.right,
            20 + safe.bottom,
          ),
          child: ConstrainedBox(
            key: const ValueKey('app_sheet_card'),
            constraints: BoxConstraints(
              maxWidth: sheetMaxW,
              maxHeight: sheetMaxH,
            ),
            child: card,
          ),
        );
      },
    );
  }

  // 经典体系（手机紧凑壳）：24 顶圆角 + borderStrong 描边 + topGlow + drag handle。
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
                    Flexible(
                      child: content(
                        sheetContext,
                        isGlass: false,
                        isRegular: false,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
  // 液态玻璃体系（手机紧凑壳）：原生磨砂折射 GlassModalSheet（design §7.1 / visual-v2 .modal-sheet）；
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
            child: content(sheetContext, isGlass: true, isRegular: false),
          ),
        ),
      );
    },
  );
}
