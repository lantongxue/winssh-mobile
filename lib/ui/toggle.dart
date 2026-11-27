import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'icon.dart';
import 'icons.dart';
import 'tokens.dart';

/// ui/Switch：liquid glass 开关（GlassSwitch），ON = primary，双端同一观感。
/// 弹簧跳转动效；玻璃瞬态（仅拨动时），可安全置于实色分组行内。
class AppSwitch extends StatelessWidget {
  const AppSwitch({super.key, required this.value, this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return GlassSwitch(
      value: value,
      onChanged: onChanged,
      activeColor: t.primary,
    );
  }
}

/// ui/Checkbox：自绘统一勾选框（token 驱动，实色内容控件）。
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
            border: Border.all(color: value ? t.primary : t.input, width: 1.5),
          ),
          child: value
              ? AppIcon(AppIcons.check, size: 14, color: t.primaryForeground)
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
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onChanged == null ? null : () => onChanged!(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Row(
          children: [
            AppCheckbox(value: value, onChanged: onChanged),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                label,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: context.tokens.foreground),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
