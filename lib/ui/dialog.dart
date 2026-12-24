import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:forui/forui.dart';
import 'package:get/get.dart';

import 'button.dart';
import 'field.dart';
import 'style.dart';
import 'theme.dart';
import 'tokens.dart';

/// ui/Dialog：双体系对话框（§5.9）。
/// - 经典：V2 .modal-alert 22pt 实色浮层（menuSurface + borderStrong + topGlow）。
Future<T?> showAppDialog<T>(
  BuildContext context, {
  required String title,
  Color? titleColor,
  Widget? icon,
  required Widget content,
  List<Widget> actions = const [],
  Color? borderColor,
  bool equalWidthActions = false,
  bool barrierDismissible = true,
}) {
  // Forui 体系：原版 showFDialog + FDialog（超椭圆 10px 圆角 + 1px colors.border + 缩放淡入动效）。
  if (AppStyle.isForui(context)) {
    final isRegular =
        MediaQuery.sizeOf(context).width >= AppBreakpoints.regular;
    final maxWidth = isRegular ? 440.0 : 344.0;
    return showFDialog<T>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: barrierDismissible,
      builder: (dialogCtx, style, animation) => ForuiThemeBridge(
        child: Builder(
          builder: (fCtx) {
            final fTheme = FTheme.of(fCtx);
            final fc = fTheme.colors;
            final dialogStyle = borderColor == null
                ? style
                : style.copyWith(
                    decoration: DecorationDelta.value(
                      ShapeDecoration(
                        color: fc.card,
                        shape: RoundedSuperellipseBorder(
                          borderRadius: fTheme.style.borderRadius.md,
                          side: BorderSide(
                            color: borderColor,
                            width: fTheme.style.borderWidth,
                          ),
                        ),
                      ),
                    ),
                  );
            return FDialog(
              animation: animation,
              style: dialogStyle,
              constraints: BoxConstraints(minWidth: 280, maxWidth: maxWidth),
              builder: (_, resolved) => Material(
                type: MaterialType.transparency,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            if (icon != null) ...[
                              icon,
                              const SizedBox(width: AppSpacing.sm),
                            ],
                            Expanded(
                              child: Text(
                                title,
                                style: resolved.titleTextStyle.copyWith(
                                  color: titleColor ?? fc.foreground,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        DefaultTextStyle(
                          style: resolved.bodyTextStyle.copyWith(height: 1.5),
                          child: content,
                        ),
                        if (actions.isNotEmpty) ...[
                          const SizedBox(height: 18),
                          if (equalWidthActions)
                            Row(
                              children: [
                                for (var i = 0; i < actions.length; i++) ...[
                                  if (i > 0)
                                    const SizedBox(width: AppSpacing.sm),
                                  Expanded(child: actions[i]),
                                ],
                              ],
                            )
                          else
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                for (var i = 0; i < actions.length; i++) ...[
                                  if (i > 0)
                                    const SizedBox(width: AppSpacing.sm),
                                  actions[i],
                                ],
                              ],
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
  // HyperOS 体系：遵循 MiuixOverlayDialog 原版规范——手机端底部锚定、大屏居中、
  // 32dp 超椭圆圆角、居中 title4 标题、windowDimming 遮罩与随键盘抬升。
  if (AppStyle.isMiuix(context)) {
    final brightness = Theme.of(context).brightness;
    final mc =
        MiuixTheme.maybeOf(context)?.colors ??
        MiuixThemeData.of(brightness).colors;
    final duration = AppMotion.of(context, const Duration(milliseconds: 260));
    final dismissLabel =
        Localizations.of<MaterialLocalizations>(
          context,
          MaterialLocalizations,
        )?.modalBarrierDismissLabel ??
        'Dismiss';
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      barrierLabel: dismissLabel,
      barrierColor: mc.windowDimming,
      transitionDuration: duration,
      transitionBuilder: (ctx, animation, _, child) {
        if (duration == Duration.zero) return child;
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        if (isMiuixLargeScreen(ctx)) {
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.85, end: 1.0).animate(curved),
              child: child,
            ),
          );
        }
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.14),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
      pageBuilder: (dialogContext, _, _) {
        return MiuixThemeBridge(
          child: Builder(
            builder: (miuixCtx) {
              final theme = MiuixTheme.of(miuixCtx);
              final isLarge = isMiuixLargeScreen(miuixCtx);
              final system = MediaQuery.paddingOf(miuixCtx);
              final imeBottom = MediaQuery.viewInsetsOf(miuixCtx).bottom;
              final panel = ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MiuixDialogDefaults.maxWidth,
                  maxHeight: isLarge
                      ? MediaQuery.sizeOf(miuixCtx).height * (2 / 3)
                      : MediaQuery.sizeOf(miuixCtx).height * 0.85,
                ),
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: MiuixDialogDefaults.backgroundColor(miuixCtx),
                    shape: const MiuixSquircleBorder(
                      cornerRadius: MiuixDialogDefaults.cornerRadius,
                    ),
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: MiuixDialogDefaults.insideMargin.width,
                      vertical: MiuixDialogDefaults.insideMargin.height,
                    ),
                    child: SingleChildScrollView(
                      child: MiuixDismissScope(
                        onDismissRequest: () {
                          if (barrierDismissible) {
                            Navigator.of(miuixCtx).pop();
                          }
                        },
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (icon != null) ...[
                              Center(child: icon),
                              const SizedBox(height: 12),
                            ],
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Text(
                                title,
                                textAlign: TextAlign.center,
                                style: theme.textStyles.title4
                                    .copyWith(
                                      fontWeight: FontWeight.w500,
                                      color:
                                          titleColor ??
                                          MiuixDialogDefaults.titleColor(
                                            miuixCtx,
                                          ),
                                    )
                                    .withMiuixWeight(
                                      theme.fontWeightAdjustment,
                                    ),
                              ),
                            ),
                            DefaultTextStyle(
                              style: theme.textStyles.body1
                                  .copyWith(color: theme.colors.onSurface)
                                  .withMiuixWeight(theme.fontWeightAdjustment),
                              child: content,
                            ),
                            if (actions.isNotEmpty) ...[
                              const SizedBox(height: 20),
                              if (equalWidthActions && actions.length == 2)
                                Row(
                                  children: [
                                    Expanded(child: actions[0]),
                                    const SizedBox(width: 12),
                                    Expanded(child: actions[1]),
                                  ],
                                )
                              else
                                Wrap(
                                  alignment: WrapAlignment.end,
                                  spacing: 12,
                                  runSpacing: 12,
                                  children: actions,
                                ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
              return Material(
                type: MaterialType.transparency,
                child: AnimatedPadding(
                  duration: const Duration(milliseconds: 150),
                  curve: Curves.easeOut,
                  padding: EdgeInsets.fromLTRB(
                    MiuixDialogDefaults.outsideMargin.width,
                    system.top + MiuixDialogDefaults.outsideMargin.height,
                    MiuixDialogDefaults.outsideMargin.width,
                    math.max(system.bottom, imeBottom) +
                        MiuixDialogDefaults.outsideMargin.height,
                  ),
                  child: Align(
                    alignment: isLarge
                        ? Alignment.center
                        : Alignment.bottomCenter,
                    child: panel,
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
  final outerTokens = context.tokens;
  return showDialog<T>(
    context: context,
    barrierColor: outerTokens.scrim,
    barrierDismissible: barrierDismissible,
    builder: (dialogContext) {
      final t = dialogContext.tokens;
      final column = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[icon, const SizedBox(height: 12)],
          Text(
            title,
            style: Theme.of(dialogContext).textTheme.titleMedium?.copyWith(
              color: titleColor ?? t.foreground,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          DefaultTextStyle(
            style: Theme.of(dialogContext).textTheme.bodySmall!
                .copyWith(color: t.foreground),
            child: content,
          ),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.lg),
            if (equalWidthActions && actions.length == 2)
              Row(
                children: [
                  Expanded(child: actions[0]),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(child: actions[1]),
                ],
              )
            else
              // Wrap 而非 Row：长按钮（如 Trust & continue）超宽时换行，
              // 不溢出 320pt platter。
              Wrap(
                alignment: WrapAlignment.end,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: actions,
              ),
          ],
        ],
      );
      final maxWidth =
          MediaQuery.sizeOf(dialogContext).width >= AppBreakpoints.regular
          ? 400.0
          : 332.0;
      // 经典体系（V2 现代极简）：22 圆角浮层 + borderStrong（危险态可着红边）+ topGlow。
      if (AppStyle.isClassic(dialogContext)) {
        return Dialog(
          backgroundColor: t.menuSurface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: borderColor ?? t.borderStrong),
          ),
          insetPadding: const EdgeInsets.all(AppSpacing.lg),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: t.topGlow)),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: column,
              ),
            ),
          ),
        );
      }
      return Dialog(
        backgroundColor: t.menuSurface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: borderColor ?? t.borderStrong),
        ),
        insetPadding: const EdgeInsets.all(AppSpacing.lg),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: column,
          ),
        ),
      );
    },
  );
}

/// 确认对话框：删除 / 密钥变更 / 断开传输等（§5.9）。返回是否确认。
/// - 经典：V2 .modal-alert 居中卡 + 等宽双按钮。
Future<bool> showAppConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String? cancelLabel,
  bool destructive = false,
}) async {
  if (AppStyle.isForui(context)) {
    final t = context.tokens;
    final result = await showAppDialog<bool>(
      context,
      title: title,
      titleColor: destructive ? t.destructive : null,
      borderColor: destructive ? t.destructive.withValues(alpha: 0.45) : null,
      barrierDismissible: !destructive,
      equalWidthActions: true,
      content: Text(message),
      actions: [
        AppButton(
          label: cancelLabel ?? 'common.cancel'.tr,
          variant: AppButtonVariant.outline,
          size: AppButtonSize.sm,
          expanded: true,
          onPressed: () =>
              Navigator.of(context, rootNavigator: true).pop(false),
        ),
        AppButton(
          label: confirmLabel,
          variant: destructive
              ? AppButtonVariant.danger
              : AppButtonVariant.primary,
          size: AppButtonSize.sm,
          expanded: true,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
        ),
      ],
    );
    return result ?? false;
  }
  if (AppStyle.isMiuix(context)) {
    final theme =
        MiuixTheme.maybeOf(context) ??
        MiuixThemeData.of(Theme.of(context).brightness);
    final result = await showAppDialog<bool>(
      context,
      title: title,
      titleColor: destructive ? theme.colors.error : null,
      barrierDismissible: !destructive,
      equalWidthActions: true,
      content: Text(
        message,
        textAlign: TextAlign.center,
        style: theme.textStyles.body1
            .copyWith(color: theme.colors.onSurfaceSecondary, height: 1.45)
            .withMiuixWeight(theme.fontWeightAdjustment),
      ),
      actions: [
        AppButton(
          label: cancelLabel ?? 'common.cancel'.tr,
          variant: AppButtonVariant.secondary,
          expanded: true,
          onPressed: () =>
              Navigator.of(context, rootNavigator: true).pop(false),
        ),
        AppButton(
          label: confirmLabel,
          variant: destructive
              ? AppButtonVariant.danger
              : AppButtonVariant.primary,
          expanded: true,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
        ),
      ],
    );
    return result ?? false;
  }
  if (AppStyle.isClassic(context)) {
    final t = context.tokens;
    final result = await showAppDialog<bool>(
      context,
      title: title,
      titleColor: destructive ? t.destructive : null,
      borderColor: destructive ? t.destructive.withValues(alpha: 0.45) : null,
      barrierDismissible: !destructive,
      equalWidthActions: true,
      content: Text(
        message,
        style: TextStyle(color: t.mutedForeground, height: 1.5, fontSize: 13.5),
      ),
      actions: [
        AppButton(
          label: cancelLabel ?? 'common.cancel'.tr,
          variant: AppButtonVariant.secondary,
          size: AppButtonSize.sm,
          expanded: true,
          onPressed: () =>
              Navigator.of(context, rootNavigator: true).pop(false),
        ),
        AppButton(
          label: confirmLabel,
          variant: destructive
              ? AppButtonVariant.danger
              : AppButtonVariant.primary,
          size: AppButtonSize.sm,
          expanded: true,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
        ),
      ],
    );
    return result ?? false;
  }
  final t = context.tokens;
  final result = await showAppDialog<bool>(
    context,
    title: title,
    titleColor: destructive ? t.destructive : null,
    borderColor: destructive ? t.destructive.withValues(alpha: 0.45) : null,
    barrierDismissible: !destructive,
    equalWidthActions: true,
    content: Text(
      message,
      style: TextStyle(color: t.mutedForeground, height: 1.5, fontSize: 13.5),
    ),
    actions: [
      AppButton(
        label: cancelLabel ?? 'common.cancel'.tr,
        variant: AppButtonVariant.secondary,
        size: AppButtonSize.sm,
        expanded: true,
        onPressed: () => Navigator.of(context, rootNavigator: true).pop(false),
      ),
      AppButton(
        label: confirmLabel,
        variant: destructive
            ? AppButtonVariant.danger
            : AppButtonVariant.primary,
        size: AppButtonSize.sm,
        expanded: true,
        onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
      ),
    ],
  );
  return result ?? false;
}

/// 文本输入对话框（新建目录 / 重命名 / 解密密码等），校验内联。返回输入值或 null。
/// [secure] 掩码输入；[initialError] 重试场景下先展示上一轮的错误；
/// [trim] 关掉首尾空白裁剪（密码/口令等秘密必须逐字保留）。
Future<String?> showAppTextDialog(
  BuildContext context, {
  required String title,
  String? label,
  String? initialValue,
  String? hint,
  required String confirmLabel,
  String? Function(String value)? validate,
  bool secure = false,
  String? initialError,
  bool trim = true,
}) {
  return showAppDialog<String>(
    context,
    title: title,
    content: _TextDialogContent(
      label: label,
      initialValue: initialValue,
      hint: hint,
      validate: validate,
      confirmLabel: confirmLabel,
      secure: secure,
      initialError: initialError,
      trim: trim,
    ),
  );
}

class _TextDialogContent extends StatefulWidget {
  const _TextDialogContent({
    this.label,
    this.initialValue,
    this.hint,
    this.validate,
    required this.confirmLabel,
    this.secure = false,
    this.initialError,
    this.trim = true,
  });

  final String? label;
  final String? initialValue;
  final String? hint;
  final String? Function(String value)? validate;
  final String confirmLabel;
  final bool secure;
  final String? initialError;
  final bool trim;

  @override
  State<_TextDialogContent> createState() => _TextDialogContentState();
}

class _TextDialogContentState extends State<_TextDialogContent> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue,
  );
  late String? _error = widget.initialError;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = widget.trim ? _controller.text.trim() : _controller.text;
    final error = widget.validate?.call(value);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppTextField(
          controller: _controller,
          label: widget.label,
          hint: widget.hint,
          error: _error,
          secure: widget.secure,
          autofocus: true,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: AppSpacing.lg),
        Row(
          children: [
            Expanded(
              child: AppButton(
                label: 'common.cancel'.tr,
                variant: AppButtonVariant.secondary,
                size: AppButtonSize.sm,
                expanded: true,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: AppButton(
                label: widget.confirmLabel,
                size: AppButtonSize.sm,
                expanded: true,
                onPressed: _submit,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
