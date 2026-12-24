import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:forui/forui.dart';

import 'icon.dart';
import 'icons.dart';
import 'style.dart';
import 'theme.dart';
import 'tokens.dart';

/// ui/Breadcrumb：V2 胶囊路径段（横向滚动，当前目录主色胶囊高亮，JetBrains Mono）。
class AppBreadcrumb extends StatelessWidget {
  const AppBreadcrumb({super.key, required this.segments, required this.onTap});

  /// 路径段（不含根斜杠）；空 = 根目录。
  final List<String> segments;
  final void Function(int index) onTap;

  @override
  Widget build(BuildContext context) {
    // Forui 体系：原版 FBreadcrumb + FBreadcrumbItem（横向可滚 + JetBrains Mono 路径段）。
    if (AppStyle.isForui(context)) {
      return ForuiThemeBridge(
        child: SizedBox(
          height: 40,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: 6,
            ),
            child: FBreadcrumb(
              children: [
                FBreadcrumbItem(
                  current: segments.isEmpty,
                  onPress: segments.isEmpty ? null : () => onTap(-1),
                  child: const Text(
                    '/',
                    style: TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 12,
                    ),
                  ),
                ),
                for (var i = 0; i < segments.length; i++)
                  FBreadcrumbItem(
                    current: i == segments.length - 1,
                    onPress: i == segments.length - 1 ? null : () => onTap(i),
                    child: Text(
                      segments[i],
                      style: const TextStyle(
                        fontFamily: 'JetBrains Mono',
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }
    // HyperOS 体系：原版 MiuixBreadcrumbBar（胶囊路径段 + 自动居中平滑滚动）。
    if (AppStyle.isMiuix(context)) {
      final items = <MiuixBreadcrumbItem>[
        const MiuixBreadcrumbItem(path: '/', text: '/'),
        for (final s in segments) MiuixBreadcrumbItem(path: s, text: s),
      ];
      return MiuixBreadcrumbBar(
        items: items,
        highlightIndex: items.length - 1,
        onItemClick: (i) => onTap(i - 1),
      );
    }
    final t = context.tokens;
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: 6,
        ),
        children: [
          _Crumb(label: '/', active: segments.isEmpty, onTap: () => onTap(-1)),
          for (var i = 0; i < segments.length; i++) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Center(
                child: AppIcon(
                  AppIcons.chevronRight,
                  size: 12,
                  color: t.mutedForeground.withValues(alpha: 0.7),
                ),
              ),
            ),
            _Crumb(
              label: segments[i],
              active: i == segments.length - 1,
              onTap: () => onTap(i),
            ),
          ],
        ],
      ),
    );
  }
}

class _Crumb extends StatelessWidget {
  const _Crumb({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: active ? t.primaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'JetBrains Mono',
            fontSize: 12,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            color: active ? t.onPrimaryContainer : t.mutedForeground,
          ),
        ),
      ),
    );
  }
}
