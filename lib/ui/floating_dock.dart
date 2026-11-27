import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'icon.dart';
import 'tokens.dart';

class FloatingDockItem {
  const FloatingDockItem({required this.icon, required this.label});

  final String icon;
  final String label;
}

/// ui/FloatingDock：悬浮圆角 dock（§7.5 已确认规格）。
/// 左右边距 20、高 64、圆角 32；card + 毛玻璃 + border + 柔和投影；
/// active 项 primary 图标 + accent 胶囊；点按 Haptics.selection()。
/// 位置（底边 = 安全区 + 10）与显隐由壳层控制。
class FloatingDock extends StatelessWidget {
  const FloatingDock({
    super.key,
    required this.items,
    required this.index,
    required this.onTap,
  });

  final List<FloatingDockItem> items;
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.dock),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          height: 64,
          decoration: BoxDecoration(
            color: t.card.withValues(alpha: 0.82),
            borderRadius: BorderRadius.circular(AppRadius.dock),
            border: Border.all(color: t.border),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.10),
                blurRadius: 24,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: _DockItem(
                    item: items[i],
                    active: i == index,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onTap(i);
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DockItem extends StatelessWidget {
  const _DockItem({
    required this.item,
    required this.active,
    required this.onTap,
  });

  final FloatingDockItem item;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      button: true,
      selected: active,
      label: item.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: AppMotion.of(context, AppMotion.fast),
          margin: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: active ? t.accent : Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.full),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppIcon(
                item.icon,
                size: AppIconSize.lg,
                color: active ? t.primary : t.mutedForeground,
              ),
              const SizedBox(height: 2),
              Text(
                item.label,
                style: TextStyle(
                  fontSize: AppFontSize.caption,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                  color: active ? t.primary : t.mutedForeground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}