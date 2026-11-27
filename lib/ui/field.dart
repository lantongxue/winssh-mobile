import 'package:flutter/material.dart';

import 'icon_button.dart';
import 'icons.dart';
import 'tokens.dart';

/// ui/Field：label + 控件 + 说明 + error（§7.5），错误内联不用 Toast（§5.9）。
class AppField extends StatelessWidget {
  const AppField({
    super.key,
    this.label,
    this.required = false,
    this.error,
    this.helper,
    required this.child,
  });

  final String? label;
  final bool required;
  final String? error;
  final String? helper;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label != null) ...[
          Text.rich(
            TextSpan(
              text: label!,
              children: [
                if (required)
                  TextSpan(
                    text: ' *',
                    style: TextStyle(color: t.destructive),
                  ),
              ],
            ),
            style: textTheme.labelMedium,
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        child,
        if (error != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            error!,
            style: textTheme.labelSmall?.copyWith(color: t.destructive),
          ),
        ] else if (helper != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(helper!, style: textTheme.labelSmall),
        ],
      ],
    );
  }
}

/// ui/Input：统一输入框，secure 变体带显示/隐藏切换。
class AppTextField extends StatefulWidget {
  const AppTextField({
    super.key,
    this.controller,
    this.label,
    this.hint,
    this.error,
    this.helper,
    this.required = false,
    this.secure = false,
    this.keyboardType,
    this.autofocus = false,
    this.enabled = true,
    this.maxLines = 1,
    this.onChanged,
    this.onSubmitted,
    this.suffix,
  });

  final TextEditingController? controller;
  final String? label;
  final String? hint;
  final String? error;
  final String? helper;
  final bool required;
  final bool secure;
  final TextInputType? keyboardType;
  final bool autofocus;
  final bool enabled;
  final int maxLines;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Widget? suffix;

  @override
  State<AppTextField> createState() => _AppTextFieldState();
}

class _AppTextFieldState extends State<AppTextField> {
  bool _obscured = true;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final secure = widget.secure && _obscured;
    return AppField(
      label: widget.label,
      required: widget.required,
      error: widget.error,
      helper: widget.helper,
      child: TextField(
        controller: widget.controller,
        obscureText: secure,
        keyboardType: widget.keyboardType,
        autofocus: widget.autofocus,
        enabled: widget.enabled,
        maxLines: widget.secure ? 1 : widget.maxLines,
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
        style: Theme.of(context).textTheme.bodyMedium,
        cursorColor: t.primary,
        decoration: InputDecoration(
          hintText: widget.hint,
          errorText: null, // 错误由 AppField 内联呈现，避免双份
          suffixIcon: widget.secure
              ? AppIconButton(
                  icon: secure ? AppIcons.eye : AppIcons.eyeOff,
                  size: 40,
                  iconSize: AppIconSize.sm,
                  color: t.mutedForeground,
                  onPressed: () => setState(() => _obscured = !_obscured),
                )
              : widget.suffix,
          suffixIconConstraints: const BoxConstraints(
            minWidth: 40,
            minHeight: 40,
          ),
        ),
      ),
    );
  }
}