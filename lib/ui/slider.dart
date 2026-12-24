import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'style.dart';
import 'tokens.dart';

/// ui/Slider：双体系滑块（Classic V2 精致滑轨 / Glass 原生 GlassSlider 瞬态折射拇指）。
/// 玻璃态下仅在拖按时抬升液态折射透镜，静止零额外着色器开销。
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
    return GlassSlider(
      value: value,
      min: min,
      max: max,
      divisions: divisions,
      label: label,
      activeColor: t.primary,
      inactiveColor:
          t.isDark ? const Color(0x33FFFFFF) : const Color(0x24000000),
      useOwnLayer: true,
      onChanged: onChanged,
    );
  }
}
