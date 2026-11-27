import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'icon.dart';
import 'icons.dart';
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
  final t = context.tokens;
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
          icon: e.icon == null
              ? null
              : AppIcon(
                  e.icon!,
                  size: 18,
                  color: e.danger ? t.destructive : t.mutedForeground,
                ),
          isDestructive: e.danger,
          isSelected: e.checked,
          trailing: e.checked
              ? AppIcon(AppIcons.check, size: 16, color: t.primary)
              : null,
          onPressed: e.onTap,
          child: Text(
            e.label,
            style: TextStyle(
              fontSize: AppFontSize.body,
              color: e.danger ? t.destructive : t.foreground,
            ),
          ),
        ),
    ],
  );
}
