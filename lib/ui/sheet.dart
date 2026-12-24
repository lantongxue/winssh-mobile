import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:forui/forui.dart';

import 'icon.dart';
import 'icon_button.dart';
import 'icons.dart';
import 'style.dart';
import 'theme.dart';
import 'tokens.dart';

/// ui/Sheet：双体系自适应弹层（手机底部弹层 ↔ 平板居中浮层 formSheet）。
///
/// - 手机紧凑壳（`< 600dp`）：
///   - Classic：24pt 顶圆角 + 1px borderStrong + topGlow + 顶部抓手；
/// - 平板宽屏（`>= 600dp`）：
///   - 切换为居中悬浮卡片（类 iPadOS formSheet），约束最大宽度（默认 [maxWidth] = 520pt）
///     与四边安全边距，避免在横屏平板上横向铺满全屏造成键值对断裂和底部按钮裁切；
///   - Classic：22pt 全圆角 + `menuSurface` + `borderStrong` + `topGlow` + `menuShadow`；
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
  EdgeInsetsGeometry? contentPadding,
}) {
  Widget content(BuildContext sheetContext, {required bool isRegular}) {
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
        : const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.sm,
            0,
          );
    final bodyPadding =
        contentPadding ??
        (isRegular
            ? EdgeInsets.fromLTRB(20, title != null ? 14 : 20, 20, 18)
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
                  size: 36,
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

  // Forui 体系：手机端用原版 showFSheet(FLayout.btt) 底部抽屉，平板宽屏用原版 showFDialog 居中模态；
  // 完整保留 Forui 1px colors.border、超椭圆圆角与 FDivider，同时支持 Flexible 子树。
  if (AppStyle.isForui(context)) {
    Widget foruiContent(BuildContext sheetCtx, {required bool regular}) {
      final fTheme = sheetCtx.theme;
      final fc = fTheme.colors;
      final headerLeading =
          leading ??
          (leadingIcon != null
              ? AppIcon(
                  leadingIcon,
                  size: 18,
                  color: leadingIconColor ?? fc.foreground,
                )
              : null);
      return Material(
        key: regular ? const ValueKey('app_sheet_card') : null,
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!regular)
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 2),
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: fc.border,
                    borderRadius: BorderRadius.circular(AppRadius.full),
                  ),
                ),
              ),
            if (title != null) ...[
              Padding(
                padding: EdgeInsets.fromLTRB(
                  regular ? 20 : 16,
                  regular ? 14 : 10,
                  regular ? 12 : 10,
                  10,
                ),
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
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: fTheme.typography.display.md.copyWith(
                                color: fc.foreground,
                                fontWeight: FontWeight.w600,
                              ),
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
                    FButton.icon(
                      variant: FButtonVariant.ghost,
                      size: FButtonSizeVariant.xs,
                      onPress: () => Navigator.of(sheetCtx).pop(),
                      child: AppIcon(
                        AppIcons.x,
                        size: AppIconSize.sm,
                        color: fc.mutedForeground,
                      ),
                    ),
                  ],
                ),
              ),
              FDivider(
                style: FDividerStyleDelta.delta(
                  color: fc.border,
                  padding: EdgeInsetsGeometryDelta.value(EdgeInsets.zero),
                ),
              ),
            ],
            Flexible(
              child: Padding(
                padding:
                    contentPadding ??
                    EdgeInsets.fromLTRB(
                      regular ? 20 : 16,
                      title != null ? 12 : 16,
                      regular ? 20 : 16,
                      regular ? 18 : 16,
                    ),
                child: child,
              ),
            ),
          ],
        ),
      );
    }

    if (isRegular) {
      final maxHeight = MediaQuery.sizeOf(context).height * maxHeightFraction;
      return showFDialog<T>(
        context: context,
        useRootNavigator: true,
        barrierDismissible: true,
        builder: (_, style, animation) => ForuiThemeBridge(
          child: Builder(
            builder: (fCtx) => FDialog(
              animation: animation,
              style: style,
              clipBehavior: Clip.antiAlias,
              constraints: BoxConstraints(
                minWidth: 320,
                maxWidth: maxWidth,
                maxHeight: maxHeight,
              ),
              builder: (innerCtx, _) => foruiContent(innerCtx, regular: true),
            ),
          ),
        ),
      );
    }

    return showFSheet<T>(
      context: context,
      side: FLayout.btt,
      useRootNavigator: true,
      mainAxisMaxRatio: maxHeightFraction,
      draggable: true,
      builder: (sheetCtx) => ForuiThemeBridge(
        child: Builder(
          builder: (fCtx) {
            final fTheme = fCtx.theme;
            final fc = fTheme.colors;
            final bottomPad = math.max(
              MediaQuery.paddingOf(fCtx).bottom,
              MediaQuery.viewInsetsOf(fCtx).bottom,
            );
            return DecoratedBox(
              decoration: ShapeDecoration(
                color: fc.card,
                shape: RoundedSuperellipseBorder(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(18),
                  ),
                  side: BorderSide(
                    color: fc.border,
                    width: fTheme.style.borderWidth,
                  ),
                ),
              ),
              child: Padding(
                padding: EdgeInsets.only(bottom: bottomPad),
                child: foruiContent(fCtx, regular: false),
              ),
            );
          },
        ),
      ),
    );
  }

  // HyperOS 体系：遵循 MiuixBottomSheet / MiuixDialog 原版规范——
  // 手机端 28dp 顶部超椭圆抽屉 + 45×4 抓手 + 居中 title4 顶栏 + 无描边；
  // 平板宽屏 32dp 超椭圆居中卡片。
  if (AppStyle.isMiuix(context)) {
    final brightness = Theme.of(context).brightness;
    final mc =
        MiuixTheme.maybeOf(context)?.colors ??
        MiuixThemeData.of(brightness).colors;
    Widget miuixContent(BuildContext sheetCtx, {required bool regular}) {
      final theme = MiuixTheme.of(sheetCtx);
      final c = theme.colors;
      final headerLeading =
          leading ??
          (leadingIcon != null
              ? AppIcon(
                  leadingIcon,
                  size: 20,
                  color: leadingIconColor ?? c.primary,
                )
              : null);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null) ...[
            Padding(
              padding: EdgeInsets.fromLTRB(
                regular ? 24 : MiuixBottomSheetDefaults.insideMargin.width,
                regular ? 18 : 6,
                regular ? 16 : 16,
                12,
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (headerLeading != null)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: headerLeading,
                    ),
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: headerLeading != null ? 36 : 40,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            textAlign: TextAlign.center,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textStyles.title4
                                .copyWith(
                                  fontWeight: FontWeight.w500,
                                  color: c.onSurface,
                                )
                                .withMiuixWeight(theme.fontWeightAdjustment),
                          ),
                        ),
                        if (titleTrailing != null) ...[
                          const SizedBox(width: 8),
                          titleTrailing,
                        ],
                      ],
                    ),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: AppIconButton(
                      icon: AppIcons.x,
                      size: 36,
                      iconSize: AppIconSize.sm,
                      onPressed: () => Navigator.of(sheetCtx).pop(),
                    ),
                  ),
                ],
              ),
            ),
            if (regular) const MiuixHorizontalDivider(),
          ],
          Flexible(
            child: Padding(
              padding:
                  contentPadding ??
                  EdgeInsets.fromLTRB(
                    MiuixBottomSheetDefaults.insideMargin.width,
                    title != null ? (regular ? 14 : 4) : 18,
                    MiuixBottomSheetDefaults.insideMargin.width,
                    18,
                  ),
              child: child,
            ),
          ),
        ],
      );
    }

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
        barrierColor: mc.windowDimming,
        transitionDuration: duration,
        transitionBuilder: (ctx, animation, _, modalChild) {
          if (duration == Duration.zero) return modalChild;
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.92, end: 1.0).animate(curved),
              child: modalChild,
            ),
          );
        },
        pageBuilder: (dialogContext, _, _) {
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
          return MiuixThemeBridge(
            child: Builder(
              builder: (miuixCtx) => Dialog(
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
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: MiuixDialogDefaults.backgroundColor(miuixCtx),
                      shape: const MiuixSquircleBorder(
                        cornerRadius: MiuixDialogDefaults.cornerRadius,
                      ),
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      child: MediaQuery.removePadding(
                        context: miuixCtx,
                        removeTop: true,
                        removeBottom: true,
                        child: miuixContent(miuixCtx, regular: true),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
    }

    return showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * maxHeightFraction,
        maxWidth: MiuixBottomSheetDefaults.maxWidth,
      ),
      barrierColor: mc.windowDimming,
      backgroundColor: MiuixBottomSheetDefaults.backgroundColor(context),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: const _MiuixTopSquircleBorder(
        cornerRadius: MiuixBottomSheetDefaults.cornerRadius,
      ),
      builder: (sheetContext) {
        final keyboardInset = MediaQuery.viewInsetsOf(sheetContext).bottom;
        return MiuixThemeBridge(
          child: Builder(
            builder: (miuixCtx) => Padding(
              padding: EdgeInsets.only(bottom: keyboardInset),
              child: SafeArea(
                top: false,
                child: MediaQuery.removePadding(
                  context: miuixCtx,
                  removeTop: true,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: 24,
                        width: double.infinity,
                        child: Center(
                          child: Container(
                            width: 45,
                            height: 4,
                            decoration: BoxDecoration(
                              color: MiuixBottomSheetDefaults.dragHandleColor(
                                miuixCtx,
                              ),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),
                      Flexible(child: miuixContent(miuixCtx, regular: false)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // 平板 / 宽屏形态：居中悬浮实色卡片，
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
          child: content(dialogContext, isRegular: true),
        );

        final card = DecoratedBox(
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
          child: Align(
            alignment: Alignment.center,
            child: SizedBox(
              width: sheetMaxW,
              child: ConstrainedBox(
                key: const ValueKey('app_sheet_card'),
                constraints: BoxConstraints(maxHeight: sheetMaxH),
                child: card,
              ),
            ),
          ),
        );
      },
    );
  }

  // 经典体系（手机紧凑壳）：24 顶圆角 + borderStrong 描边 + topGlow + drag handle。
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
                  Flexible(child: content(sheetContext, isRegular: false)),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// 顶部双角超椭圆边框（同 flutter_miuix MiuixBottomSheet `_TopSquircleBorder` 曲线）。
class _MiuixTopSquircleBorder extends ShapeBorder {
  const _MiuixTopSquircleBorder({required this.cornerRadius});

  final double cornerRadius;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final path = Path();
    final r = cornerRadius.clamp(0.0, rect.width / 2);
    const control = 0.643;
    final handle = r * (1 - control);
    path
      ..moveTo(rect.left + r, rect.top)
      ..lineTo(rect.right - r, rect.top)
      ..cubicTo(
        rect.right - handle,
        rect.top,
        rect.right,
        rect.top + handle,
        rect.right,
        rect.top + r,
      )
      ..lineTo(rect.right, rect.bottom)
      ..lineTo(rect.left, rect.bottom)
      ..lineTo(rect.left, rect.top + r)
      ..cubicTo(
        rect.left,
        rect.top + handle,
        rect.left + handle,
        rect.top,
        rect.left + r,
        rect.top,
      )
      ..close();
    return path;
  }

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) =>
      _MiuixTopSquircleBorder(cornerRadius: cornerRadius * t);
}
