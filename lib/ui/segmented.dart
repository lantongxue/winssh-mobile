import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:forui/forui.dart';

import 'style.dart';
import 'theme.dart';
import 'tokens.dart';

class AppSegment<T> {
  const AppSegment({required this.value, required this.label});

  final T value;
  final String label;
}

/// ui/SegmentedControl：Material 与 Miuix 分段控件，
/// 统一指示器与 jelly 物理（§7.0 两端一致），可置于实色面内。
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
    // Forui 体系：原版 FTabs 分段胶囊（muted 轨道 + card 活跃滑块）。
    if (AppStyle.isForui(context)) {
      final safeIndex = index < 0 ? 0 : index;
      return ForuiThemeBridge(
        child: FTabs(
          control: FTabControl.lifted(
            index: safeIndex,
            onChange: (i) {
              if (i >= 0 && i < segments.length && segments[i].value != value) {
                onChanged(segments[i].value);
              }
            },
          ),
          style: const FTabsStyleDelta.delta(spacing: 0),
          children: [
            for (final s in segments)
              FTabEntry(
                label: Text(
                  s.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                child: const SizedBox.shrink(),
              ),
          ],
        ),
      );
    }
    // HyperOS 体系：原版 MiuixTabRowWithContour（超椭圆凹槽 + 滑动高亮胶囊）。
    if (AppStyle.isMiuix(context)) {
      return MiuixTabRowWithContour(
        tabs: [for (final s in segments) s.label],
        selectedTabIndex: index < 0 ? 0 : index,
        onTabSelected: (i) {
          if (i >= 0 && i < segments.length && segments[i].value != value) {
            onChanged(segments[i].value);
          }
        },
      );
    }
    // 经典体系（V2 现代极简）：圆角凹槽轨道 + 立体滑块；保留 SegmentedButton 以兼容语义/测试。
    if (AppStyle.isClassic(context)) {
      final t = context.tokens;
      final selected = index < 0 ? segments.first.value : value;
      return SegmentedButton<T>(
        segments: [
          for (final s in segments)
            ButtonSegment(
              value: s.value,
              label: Text(
                s.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        selected: {selected},
        showSelectedIcon: false,
        onSelectionChanged: (set) {
          if (set.isNotEmpty && set.first != value) onChanged(set.first);
        },
        style: SegmentedButton.styleFrom(
          backgroundColor: t.muted,
          foregroundColor: t.mutedForeground,
          selectedBackgroundColor: t.primaryContainer,
          selectedForegroundColor: t.onPrimaryContainer,
          side: BorderSide(color: t.border),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          visualDensity: VisualDensity.compact,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(11),
          ),
          minimumSize: Size(0, height),
          maximumSize: Size(double.infinity, height),
        ),
      );
    }
    final t = context.tokens;
    final selected = index < 0 ? segments.first.value : value;
    return SegmentedButton<T>(
      segments: [
        for (final s in segments)
          ButtonSegment(value: s.value, label: Text(s.label)),
      ],
      selected: {selected},
      showSelectedIcon: false,
      onSelectionChanged: (set) {
        if (set.isNotEmpty && set.first != value) onChanged(set.first);
      },
      style: SegmentedButton.styleFrom(
        backgroundColor: t.muted,
        foregroundColor: t.mutedForeground,
        selectedBackgroundColor: t.primaryContainer,
        selectedForegroundColor: t.onPrimaryContainer,
        side: BorderSide(color: t.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
        minimumSize: Size(0, height),
        maximumSize: Size(double.infinity, height),
      ),
    );
  }
}
