import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

class AppSegment<T> {
  const AppSegment({required this.value, required this.label});

  final T value;
  final String label;
}

/// ui/SegmentedControl：liquid glass 分段（GlassSegmentedControl），
/// 流体玻璃指示器 + 原生 jelly 物理（§7.0 两端一致）。玻璃瞬态，可置于实色面内。
class AppSegmentedControl<T> extends StatelessWidget {
  const AppSegmentedControl({
    super.key,
    required this.segments,
    required this.value,
    required this.onChanged,
    this.height = 36,
  });

  final List<AppSegment<T>> segments;
  final T value;
  final ValueChanged<T> onChanged;
  final double height;

  @override
  Widget build(BuildContext context) {
    final index = segments.indexWhere((s) => s.value == value);
    return GlassSegmentedControl(
      height: height,
      segments: [for (final s in segments) GlassSegment(label: s.label)],
      selectedIndex: index < 0 ? 0 : index,
      onSegmentSelected: (i) {
        if (i >= 0 && i < segments.length && segments[i].value != value) {
          onChanged(segments[i].value);
        }
      },
    );
  }
}
