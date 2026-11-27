import 'package:flutter/material.dart';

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

/// ui/Menu：统一锚定弹层菜单（长按 / 工具栏 [⋯]）。
/// [context] 取触发控件自身（Builder 包裹），菜单锚定其左下。
Future<void> showAppMenu(
  BuildContext context,
  List<AppMenuEntry> entries,
) async {
  final t = context.tokens;
  final box = context.findRenderObject() as RenderBox?;
  final overlay =
      Overlay.of(context).context.findRenderObject() as RenderBox?;
  if (box == null || overlay == null) return;
  final origin = box.localToGlobal(Offset(0, box.size.height), ancestor: overlay);
  final id = await showMenu<String>(
    context: context,
    position: RelativeRect.fromLTRB(
      origin.dx,
      origin.dy + 4,
      overlay.size.width - origin.dx - box.size.width,
      overlay.size.height - origin.dy,
    ),
    items: [
      for (final e in entries)
        PopupMenuItem<String>(
          value: e.id,
          height: 44,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (e.icon != null) ...[
                AppIcon(
                  e.icon!,
                  size: 16,
                  color: e.danger ? t.destructive : t.mutedForeground,
                ),
                const SizedBox(width: AppSpacing.md),
              ],
              Text(
                e.label,
                style: TextStyle(
                  fontSize: AppFontSize.body,
                  color: e.danger ? t.destructive : t.foreground,
                ),
              ),
              if (e.checked) ...[
                const SizedBox(width: AppSpacing.md),
                AppIcon(AppIcons.check, size: 16, color: t.primary),
              ],
            ],
          ),
        ),
    ],
  );
  if (id == null) return;
  for (final e in entries) {
    if (e.id == id) {
      e.onTap?.call();
      return;
    }
  }
}