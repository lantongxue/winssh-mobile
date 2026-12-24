import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:forui/forui.dart';

import 'icon.dart';
import 'icons.dart';
import 'style.dart';
import 'theme.dart';
import 'tokens.dart';

/// ui/Switch：Material / Miuix 开关，双端同一交互。
/// 弹簧跳转动效，可安全置于实色分组行内。
class AppSwitch extends StatelessWidget {
  const AppSwitch({super.key, required this.value, this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    // Forui 体系：原版 FSwitch。
    if (AppStyle.isForui(context)) {
      return ForuiThemeBridge(
        child: FSwitch(
          value: value,
          enabled: onChanged != null,
          onChange: onChanged,
        ),
      );
    }
    // HyperOS 体系：原版 MiuixSwitch（49×28 胶囊轨道 + Folme 弹簧拇指 + 拖拽切换）。
    if (AppStyle.isMiuix(context)) {
      return MiuixSwitch(
        value: value,
        onChanged: onChanged,
        enabled: onChanged != null,
      );
    }
    // 经典体系：M3 Switch（ON = primary，拇指放大）。
    if (AppStyle.isClassic(context)) {
      return Switch(value: value, onChanged: onChanged);
    }
    return Switch(value: value, onChanged: onChanged);
  }
}

/// ui/Checkbox：自绘统一勾选框（token 驱动，实色内容控件）。
class AppCheckbox extends StatelessWidget {
  const AppCheckbox({super.key, required this.value, this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    // Forui 体系：原版 FCheckbox。
    if (AppStyle.isForui(context)) {
      return ForuiThemeBridge(
        child: FCheckbox(
          value: value,
          enabled: onChanged != null,
          onChange: onChanged,
        ),
      );
    }
    // HyperOS 体系：原版 MiuixCheckbox（26dp 圆形 + trim 勾号动效 + sink 按压反馈）。
    if (AppStyle.isMiuix(context)) {
      return MiuixCheckbox(
        value: value,
        enabled: onChanged != null,
        onChanged: onChanged == null ? null : (v) => onChanged!(v ?? false),
      );
    }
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
              ? AppIcon(
                  AppIcons.check,
                  size: 14,
                  color: t.primaryForeground,
                  preserveColor: true,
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
