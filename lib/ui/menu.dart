import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'icon.dart';
import 'icons.dart';
import 'style.dart';
import 'tokens.dart';

class AppMenuEntry {
  const AppMenuEntry({
    required this.id,
    required this.label,
    this.icon,
    this.iconColor,
    this.danger = false,
    this.checked = false,
    this.onTap,
  });

  final String id;
  final String label;
  final String? icon;
  final Color? iconColor;
  final bool danger;
  final bool checked;
  final VoidCallback? onTap;
}

/// ui/Menu：双体系上下文菜单（Classic V2 底部弹层 + drag handle + 语义图标 /
/// Glass showGlassContextMenu 锚定浮层）。
Future<void> showAppMenu(
  BuildContext context,
  List<AppMenuEntry> entries,
) async {
  if (entries.isEmpty) return;
  // 经典体系（V2 现代极简）：24 顶圆角 + 1px 描边 + drag handle + 语义彩色图标。
  if (AppStyle.isClassic(context)) {
    final t = context.tokens;
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: t.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: t.border),
      ),
      builder: (sc) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.sm,
            10,
            AppSpacing.sm,
            AppSpacing.sm,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: t.mutedForeground.withValues(alpha: 0.38),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              for (final e in entries)
                ListTile(
                  dense: true,
                  visualDensity: const VisualDensity(vertical: -0.5),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: 2,
                  ),
                  leading: e.icon == null
                      ? null
                      : AppIcon(
                          e.icon!,
                          size: 18,
                          color: e.danger
                              ? t.destructive
                              : (e.iconColor ?? t.mutedForeground),
                        ),
                  title: Text(
                    e.label,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                      color: e.danger ? t.destructive : t.foreground,
                    ),
                  ),
                  trailing: e.checked
                      ? AppIcon(AppIcons.check, size: 16, color: t.primary)
                      : null,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  onTap: () {
                    Navigator.of(sc).pop();
                    e.onTap?.call();
                  },
                ),
            ],
          ),
        ),
      ),
    );
    return;
  }
  final box = context.findRenderObject() as RenderBox?;
  if (box == null || !box.hasSize) return;
  final targetRect = box.localToGlobal(Offset.zero) & box.size;
  await showGlassContextMenu<void>(
    context: context,
    targetRect: targetRect,
    menuWidth: 220,
    actions: [
      for (final e in entries)
        GlassContextMenuAction(
          icon: e.icon == null ? null : AppIcon(e.icon!, size: 18),
          isDestructive: e.danger,
          isSelected: e.checked,
          trailing: e.checked ? AppIcon(AppIcons.check, size: 16) : null,
          onPressed: e.onTap,
          child: Text(e.label),
        ),
    ],
  );
}
