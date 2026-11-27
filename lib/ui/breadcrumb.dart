import 'package:flutter/material.dart';

import 'icon.dart';
import 'icons.dart';
import 'tokens.dart';

/// ui/Breadcrumb：横向滚动路径段（§5.5）。
class AppBreadcrumb extends StatelessWidget {
  const AppBreadcrumb({
    super.key,
    required this.segments,
    required this.onTap,
  });

  /// 路径段（不含根斜杠）；空 = 根目录。
  final List<String> segments;
  final void Function(int index) onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        children: [
          _Crumb(
            label: '/',
            active: segments.isEmpty,
            onTap: () => onTap(-1),
          ),
          for (var i = 0; i < segments.length; i++) ...[
            AppIcon(
              AppIcons.chevronRight,
              size: 14,
              color: t.mutedForeground,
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
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        child: Text(
          label,
          style: TextStyle(
            fontSize: AppFontSize.secondary,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            color: active ? t.foreground : t.mutedForeground,
          ),
        ),
      ),
    );
  }
}