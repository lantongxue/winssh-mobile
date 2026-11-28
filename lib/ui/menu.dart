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
    this.danger = false,
    this.checked = false,
    this.onTap,
  });

  final String id;
  final String label;
  final String? icon;
  final bool danger;
  final bool checked;
  final VoidCallback? onTap;
}

/// ui/Menu：liquid glass 锚定弹层菜单（showGlassContextMenu，瞬态玻璃 platter）。
/// [context] 取触发控件自身（Builder 包裹），菜单锚定其全局矩形；
/// 点选自动收起并触发 onTap，双端同一形态（长按 / 工具栏 [⋯]）。
Future<void> showAppMenu(
  BuildContext context,
  List<AppMenuEntry> entries,
) async {
  if (entries.isEmpty) return;
  // 经典体系：M3 底部菜单（surfaceContainerLow、28 顶圆角），点选收起并触发。
  // isScrollControlled + 滚动内容（同 ui/Sheet）：默认 9/16 高度上限会截断
  // 长菜单（SFTP [⋯] 8 项在矮窗口溢出，bug 截图 2026-11-28）；随内容增高、
  // 超出可用高度时内部滚动。
  if (AppStyle.isClassic(context)) {
    final t = context.tokens;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: t.surfaceContainerLow,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadius.xxl),
        ),
      ),
      builder: (sc) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final e in entries)
                ListTile(
                  leading: e.icon == null
                      ? null
                      : AppIcon(
                          e.icon!,
                          size: 18,
                          color: e.danger ? t.destructive : t.mutedForeground,
                        ),
                  title: Text(
                    e.label,
                    style: TextStyle(
                      color: e.danger ? t.destructive : t.foreground,
                    ),
                  ),
                  trailing: e.checked
                      ? AppIcon(AppIcons.check, size: 16, color: t.primary)
                      : null,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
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
