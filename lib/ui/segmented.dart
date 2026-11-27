import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'tokens.dart';

class AppSegment<T> {
  const AppSegment({required this.value, required this.label});

  final T value;
  final String label;
}

/// ui/SegmentedControl：自绘胶囊分段 + 选中滑块（§7.0 两端一致，不用系统件）。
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
    final t = context.tokens;
    final index = segments.indexWhere((s) => s.value == value);
    final duration = AppMotion.of(context, AppMotion.fast);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final segWidth = width / segments.length;
        return Container(
          height: height,
          decoration: BoxDecoration(
            color: t.muted,
            borderRadius: BorderRadius.circular(AppRadius.full),
          ),
          child: Stack(
            children: [
              if (index >= 0)
                AnimatedPositioned(
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  left: index * segWidth + 2,
                  top: 2,
                  bottom: 2,
                  width: segWidth - 4,
                  child: Container(
                    decoration: BoxDecoration(
                      color: t.card,
                      borderRadius: BorderRadius.circular(AppRadius.full),
                      border: Border.all(color: t.border),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.06),
                          blurRadius: 4,
                          offset: const Offset(0, 1),
                        ),
                      ],
                    ),
                  ),
                ),
              Row(
                children: [
                  for (final s in segments)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: s.value == value,
                        label: s.label,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            if (s.value != value) {
                              HapticFeedback.selectionClick();
                              onChanged(s.value);
                            }
                          },
                          child: Center(
                            child: Text(
                              s.label,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: AppFontSize.secondary,
                                fontWeight: s.value == value
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: s.value == value
                                    ? t.foreground
                                    : t.mutedForeground,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}