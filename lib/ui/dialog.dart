import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'button.dart';
import 'field.dart';
import 'style.dart';
import 'tokens.dart';

/// ui/Dialog：liquid glass 对话框（§5.9）。
/// 自定义内容用实色玻璃 platter（GlassContainer.card + solid）居中呈现；
/// 标准确认用 GlassDialog.show（原生 iOS 26/27 alert）。
Future<T?> showAppDialog<T>(
  BuildContext context, {
  required String title,
  Widget? icon,
  required Widget content,
  List<Widget> actions = const [],
  Color? borderColor,
  bool equalWidthActions = false,
  bool barrierDismissible = true,
}) {
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (dialogContext) {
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
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          DefaultTextStyle(
            style: Theme.of(dialogContext).textTheme.bodySmall!,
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
      // 经典体系（V2 现代极简）：22 圆角卡片 + 1px 精致描边（危险态可着红边）。
      if (AppStyle.isClassic(dialogContext)) {
        final t = dialogContext.tokens;
        return Dialog(
          backgroundColor: t.surfaceContainerHigh,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: borderColor ?? t.border),
          ),
          insetPadding: const EdgeInsets.all(AppSpacing.lg),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 332),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: column,
            ),
          ),
        );
      }
      // Dialog 外壳透明（仅作语义/测试锚点），可见 platter 为实色玻璃卡片。
      return Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.all(AppSpacing.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: GlassContainer.card(
            surfaceStyle: GlassSurfaceStyle.solid,
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: column,
          ),
        ),
      );
    },
  );
}

/// 确认对话框：删除 / 密钥变更 / 断开传输等（§5.9）。返回是否确认。
/// 原生 GlassDialog：primary 胶囊自动桥接 colorScheme.primary（token）。
Future<bool> showAppConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String? cancelLabel,
  bool destructive = false,
}) async {
  // 经典体系：M3 AlertDialog（右对齐 text 按钮，destructive 着 error）。
  if (AppStyle.isClassic(context)) {
    final t = context.tokens;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: !destructive,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.xxl),
        ),
        backgroundColor: Theme.of(dialogContext).colorScheme.surfaceContainerHigh,
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(cancelLabel ?? 'common.cancel'.tr),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: destructive ? t.destructive : t.primary,
            ),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return result ?? false;
  }
  final result = await GlassDialog.show<bool>(
    context: context,
    title: title,
    message: message,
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
        Wrap(
          alignment: WrapAlignment.end,
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            AppButton(
              label: 'common.cancel'.tr,
              variant: AppButtonVariant.ghost,
              size: AppButtonSize.sm,
              onPressed: () => Navigator.of(context).pop(),
            ),
            AppButton(
              label: widget.confirmLabel,
              size: AppButtonSize.sm,
              onPressed: _submit,
            ),
          ],
        ),
      ],
    );
  }
}
