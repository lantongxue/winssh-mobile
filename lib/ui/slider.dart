import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:forui/forui.dart';

import 'style.dart';
import 'theme.dart';
import 'tokens.dart';

/// ui/Slider：Material 与 Miuix 双体系滑块。
/// 拖按时提供抬升反馈，静止状态不增加额外开销。
class AppSlider extends StatelessWidget {
  const AppSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 0.0,
    this.max = 1.0,
    this.divisions,
    this.label,
  });

  final double value;
  final ValueChanged<double>? onChanged;
  final double min;
  final double max;
  final int? divisions;
  final String? label;

  @override
  Widget build(BuildContext context) {
    // Forui 体系：原版 FSlider（中性高对比轨道 + 圆形手柄 + 触摸交互）。
    if (AppStyle.isForui(context)) {
      final span = (max - min).abs() < 1e-9 ? 1.0 : (max - min);
      final normalized = ((value - min) / span).clamp(0.0, 1.0);
      return ForuiThemeBridge(
        child: FSlider(
          enabled: onChanged != null,
          control: FSliderControl.liftedContinuous(
            value: FSliderValue(max: normalized),
            stepPercentage: (divisions != null && divisions! > 0)
                ? 1.0 / divisions!
                : null,
            onChange: (sliderVal) {
              if (onChanged == null) return;
              var raw = min + sliderVal.max * span;
              if (divisions != null && divisions! > 0) {
                final step = span / divisions!;
                raw = (min + ((raw - min) / step).round() * step).clamp(
                  min,
                  max,
                );
              }
              onChanged!(raw);
            },
          ),
        ),
      );
    }
    // HyperOS 体系：原版 MiuixSlider（胶囊滑轨 + 触觉档位）。
    // Flutter divisions 段数 = MiuixSlider steps + 1。
    if (AppStyle.isMiuix(context)) {
      return MiuixSlider(
        value: value,
        min: min,
        max: max,
        steps: (divisions != null && divisions! > 1) ? divisions! - 1 : 0,
        enabled: onChanged != null,
        onValueChanged: onChanged ?? (_) {},
      );
    }
    final t = context.tokens;
    if (AppStyle.isClassic(context)) {
      return SliderTheme(
        data: SliderTheme.of(context).copyWith(
          activeTrackColor: t.primary,
          inactiveTrackColor: t.border,
          thumbColor: t.primarySolid,
          overlayColor: t.primary.withValues(alpha: 0.14),
          trackHeight: 4,
        ),
        child: Slider(
          value: value,
          min: min,
          max: max,
          divisions: divisions,
          label: label,
          onChanged: onChanged,
        ),
      );
    }
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        activeTrackColor: t.primary,
        inactiveTrackColor: t.border,
        thumbColor: t.primarySolid,
        overlayColor: t.primary.withValues(alpha: 0.14),
        trackHeight: 4,
      ),
      child: Slider(
        value: value,
        min: min,
        max: max,
        divisions: divisions,
        label: label,
        onChanged: onChanged,
      ),
    );
  }
}
