import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'icon.dart';
import 'icons.dart';
import 'tokens.dart';

/// ui/Switch：自绘统一开关（§7.0），ON = primary，双端同一观感。
class AppSwitch extends StatelessWidget {
  const AppSwitch({super.key, required this.value, this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final duration = AppMotion.of(context, AppMotion.fast);
    return Semantics(
      toggled: value,
      enabled: onChanged != null,
      child: GestureDetector(
        onTap: onChanged == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onChanged!(!value);
              },
        child: AnimatedContainer(
          duration: duration,
          curve: Curves.easeOutCubic,
          width: 51,
          height: 31,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: value ? t.primary : t.input,
            borderRadius: BorderRadius.circular(AppRadius.full),
          ),
          child: AnimatedAlign(
            duration: duration,
            curve: Curves.easeOutCubic,
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 27,
              height: 27,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.15),
                    blurRadius: 3,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// ui/Checkbox：自绘统一勾选框。
class AppCheckbox extends StatelessWidget {
  const AppCheckbox({super.key, required this.value, this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final duration = AppMotion.of(context, AppMotion.fast);
    return Semantics(
      checked: value,
      enabled: onChanged != null,
      child: GestureDetector(
        onTap: onChanged == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onChanged!(!value);
              },
        child: AnimatedContainer(
          duration: duration,
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            color: value ? t.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.sm),
            border: Border.all(
              color: value ? t.primary : t.input,
              width: 1.5,
            ),
          ),
          child: value
              ? AppIcon(
                  AppIcons.check,
                  size: 14,
                  color: t.primaryForeground,
                )
              : null,
        ),
      ),
    );
  }
}

/// 勾选框 + 标签行（表单常用组合）。
class AppCheckboxLabel extends StatelessWidget {
  const AppCheckboxLabel({
    super.key,
    required this.value,
    required this.label,
    this.onChanged,
  });

  final bool value;
  final String label;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onChanged == null ? null : () => onChanged!(!value),
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Row(
          children: [
            AppCheckbox(value: value, onChanged: onChanged),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                label,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: context.tokens.foreground,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}