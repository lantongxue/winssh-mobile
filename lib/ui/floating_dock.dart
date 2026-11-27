import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'icon.dart';
import 'tokens.dart';

class FloatingDockItem {
  const FloatingDockItem({required this.icon, required this.label});

  final String icon;
  final String label;
}

/// ui/FloatingDock：liquid glass 悬浮导航栏（GlassTabBar.bottom）。
///
/// §7.5 / §7.0：Flutter/Impeller 双端同一渲染，无平台分叉。
/// - 玻璃 platter 悬浮胶囊（horizontalPadding/verticalPadding 20 内缩、全圆角），
///   选中指示器与前景色交库默认（系统蓝 accent + 原生 iOS 26/27 jelly 物理与 lifted lens 光学）。
/// - 选中/未选中图标与标签色由库按内容亮度原生解析，不再注入品牌色。
/// - 经 GlassScaffold.bottomBar 槽位渲染：自动预留底部留白与安全区
///   （iOS 胶囊原生悬浮于 home indicator 之上，Android 显式上推）。
/// - dock 显隐由 [visible] 控制（false 时无 bottomBar，body 占满）。
class FloatingDock extends StatelessWidget {
  const FloatingDock({
    super.key,
    required this.items,
    required this.index,
    required this.onTap,
    required this.body,
    this.visible = true,
  });

  final List<FloatingDockItem> items;
  final int index;
  final ValueChanged<int> onTap;
  final Widget body;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return GlassScaffold(
      backgroundColor: t.background,
      extendBody: false,
      // GlassScaffold 为 Cupertino 基座，bottomBar 槽位无 Material
      // DefaultTextStyle；透明 Material 兜底，避免 dock 标签回退黄下划线样式。
      bottomBar: visible
          ? Material(
              type: MaterialType.transparency,
              child: GlassTabBar.bottom(
                selectedIndex: index,
                onTabSelected: onTap,
                tabs: [
                  for (final item in items)
                    GlassTab(
                      icon: AppIcon(item.icon, size: AppIconSize.lg),
                      label: item.label,
                      semanticLabel: item.label,
                    ),
                ],
              ),
            )
          : null,
      body: body,
    );
  }
}
