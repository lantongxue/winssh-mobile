import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'button.dart';
import 'field.dart';
import 'style.dart';
import 'surface.dart';
import 'tokens.dart';

/// ui/Dialog：双体系对话框（§5.9）。
/// - 经典：V2 .modal-alert 22pt 实色浮层（menuSurface + borderStrong + topGlow）。
/// - 玻璃：自定义内容用 iOS 27 满磨砂折射液态玻璃托盘居中呈现（支持危险红边与红标题）；
///   标准确认用 GlassDialog.show（原生 iOS 26/27 alert）。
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
          if (icon != null) ...[
            icon,
            const SizedBox(height: 12),
          ],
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
            style: Theme.of(dialogContext).textTheme.bodySmall!.copyWith(
              color: t.foreground,
            ),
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
      // 玻璃体系：Dialog 外壳透明（保留语义/测试锚点），内层为满磨砂 iOS 27 液态玻璃托盘。
      const radius = 28.0;
      Widget platter = GlassContainer(
        useOwnLayer: true,
        quality: GlassQuality.premium,
        settings: glassOverlaySettings(dialogContext),
        shape: const LiquidRoundedSuperellipse(borderRadius: radius),
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: column,
      );
      if (borderColor != null) {
        platter = DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: borderColor, width: 1.2),
          ),
          child: platter,
        );
      }
      return Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.all(AppSpacing.lg),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: RepaintBoundary(child: platter),
        ),
      );
    },
  );
}

/// 确认对话框：删除 / 密钥变更 / 断开传输等（§5.9）。返回是否确认。
/// - 经典：V2 .modal-alert 居中卡 + 等宽双按钮。
/// - 玻璃：原生 GlassDialog.show（iOS 26/27 alert platter）。
Future<bool> showAppConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String? cancelLabel,
  bool destructive = false,
}) async {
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
          onPressed: () =>
              Navigator.of(context, rootNavigator: true).pop(true),
        ),
      ],
    );
    return result ?? false;
  }
  final result = await GlassDialog.show<bool>(
    context: context,
    title: title,
    message: message,
    settings: glassOverlaySettings(context),
    barrierDismissible: !destructive,
    actions: [
      GlassDialogAction(
        label: cancelLabel ?? 'common.cancel'.tr,
        onPressed: () => Navigator.of(context).pop(false),
      ),
      GlassDialogAction(
        label: confirmLabel,
        isPrimary: !destructive,
        isDestructive: destructive,
        onPressed: () => Navigator.of(context).pop(true),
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
