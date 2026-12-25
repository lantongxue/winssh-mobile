import 'package:flutter/material.dart';

import 'icon.dart';
import 'tokens.dart';

/// 统一语义实心图标徽标瓦片（与 `OsPlatformTile` 同源设计语言）：
/// 无描边柔和语义底托（深色 14% / 浅色 10%）+ 同色面性实心字形（`preserveColor: true`）。
/// 在 Miuix / Classic / Forui 三套视觉体系及深浅外观下保持一致的视觉体量与色彩层级。
class AppIconTile extends StatelessWidget {
  const AppIconTile({
    super.key,
    required this.icon,
    this.color,
    this.neutral = false,
    this.size = 28,
    this.radius,
    this.iconSize,
  });

  final String icon;
  final Color? color;

  /// 为 true 时使用中性石板配色（`AppTokens.hostTileNeutral`），用于存储/关于等低强调入口。
  final bool neutral;

  final double size;
  final double? radius;
  final double? iconSize;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tone = neutral
        ? t.hostTileNeutral
        : t.hostTileTone(color ?? t.primary);
    final resolvedRadius = radius ?? (size * 0.29);
    final resolvedIconSize = iconSize ?? (size * 0.54).clamp(11.0, 21.0);

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tone.bg,
        borderRadius: BorderRadius.circular(resolvedRadius),
      ),
      child: AppIcon(
        icon,
        size: resolvedIconSize,
        color: tone.fg,
        preserveColor: true,
      ),
    );
  }
}
