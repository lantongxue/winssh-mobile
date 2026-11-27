import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'button.dart';
import 'field.dart';
import 'tokens.dart';

/// ui/Dialog：统一对话框（alertdialog 语义，destructive 明确）。
Future<T?> showAppDialog<T>(
  BuildContext context, {
  required String title,
  required Widget content,
  List<Widget> actions = const [],
  bool barrierDismissible = true,
}) {
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: content,
      actionsPadding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      actions: actions,
    ),
  );
}

/// 确认对话框：删除 / 密钥变更 / 断开传输等（§5.9）。返回是否确认。
Future<bool> showAppConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String? cancelLabel,
  bool destructive = false,
}) async {
  final result = await showAppDialog<bool>(
    context,
    title: title,
    barrierDismissible: !destructive,
    content: Text(
      message,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        color: context.tokens.foreground,
      ),
    ),
    actions: [
      AppButton(
        label: cancelLabel ?? 'common.cancel'.tr,
        variant: AppButtonVariant.ghost,
        size: AppButtonSize.sm,
        onPressed: () => Navigator.of(context).pop(false),
      ),
      AppButton(
        label: confirmLabel,
        variant: destructive
            ? AppButtonVariant.danger
            : AppButtonVariant.primary,
        size: AppButtonSize.sm,
        onPressed: () => Navigator.of(context).pop(true),
      ),
    ],
  );
  return result ?? false;
}

/// 文本输入对话框（新建目录 / 重命名 / 解密密码等），校验内联。返回输入值或 null。
/// [secure] 掩码输入；[initialError] 重试场景下先展示上一轮的错误。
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
  });

  final String? label;
  final String? initialValue;
  final String? hint;
  final String? Function(String value)? validate;
  final String confirmLabel;
  final bool secure;
  final String? initialError;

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
    final value = _controller.text.trim();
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
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            AppButton(
              label: 'common.cancel'.tr,
              variant: AppButtonVariant.ghost,
              size: AppButtonSize.sm,
              onPressed: () => Navigator.of(context).pop(),
            ),
            const SizedBox(width: AppSpacing.sm),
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