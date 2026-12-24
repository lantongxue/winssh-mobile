import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:forui/forui.dart';

import 'style.dart';
import 'theme.dart';
import 'tokens.dart';

/// ui/FilterChip：主机列表的范围 / 协议 / 分组筛选片（自绘 solid，双端同源）。
///
/// V3 胶囊形态：
/// - 经典体系：未选中为卡片面 + 1px 描边；选中态为 primaryContainer 浅蓝底 + 柔和主色描边。
/// - 默认体系：未选中为无描边实色胶囊；选中态为实心 iOS 系统蓝底 + 白字。
/// - [inlineCount] = true 时将计数并入同一 Text.rich（等宽数字），紧凑且避免文本查找与组头碰撞。
class AppFilterChip extends StatelessWidget {
  const AppFilterChip({
    super.key,
    required this.label,
    this.count,
    this.selected = false,
    this.dotColor,
    this.inlineCount = false,
    this.compact = false,
    this.onTap,
  });

  final String label;
  final String? count;
  final bool selected;
  final Color? dotColor;
  final bool inlineCount;
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final theme = Theme.of(context);
    // Forui 体系：原版 FButton 胶囊筛选片（选中 primary 黑/白实底，未选中 outline 清晰 1px 描边）。
    if (AppStyle.isForui(context)) {
      return ForuiThemeBridge(
        child: Builder(
          builder: (fCtx) {
            final fTheme = fCtx.theme;
            final fc = fTheme.colors;
            final fg = selected ? fc.primaryForeground : fc.foreground;
            final fontSize = compact ? 11.5 : 12.0;
            final countSize = compact ? 10.5 : 11.0;
            final labelStyle = fTheme.typography.body.xs.copyWith(
              fontSize: fontSize,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: fg,
            );
            final countStyle = TextStyle(
              fontFamily: 'JetBrains Mono',
              fontSize: countSize,
              fontWeight: FontWeight.w600,
              color: fg.withValues(alpha: selected ? 0.86 : 0.64),
            );
            final radius = fTheme.style.borderRadius.pill;
            return Semantics(
              button: true,
              selected: selected,
              label: count == null ? label : '$label $count',
              child: FButton(
                variant: selected
                    ? FButtonVariant.primary
                    : FButtonVariant.outline,
                size: FButtonSizeVariant.xs,
                mainAxisSize: MainAxisSize.min,
                selected: selected,
                style: FButtonStyleDelta.delta(
                  decoration: FVariantsDelta.delta([
                    FVariantOperation.all(
                      DecorationDelta.shapeDelta(
                        shape: RoundedSuperellipseBorder(
                          borderRadius: radius,
                          side: selected
                              ? BorderSide.none
                              : BorderSide(
                                  color: fc.border,
                                  width: fTheme.style.borderWidth,
                                ),
                        ),
                      ),
                    ),
                  ]),
                  contentStyle: FButtonContentStyleDelta.delta(
                    padding: EdgeInsetsGeometryDelta.value(
                      EdgeInsets.symmetric(
                        horizontal: compact ? 10 : 12,
                        vertical: compact ? 4 : 5,
                      ),
                    ),
                  ),
                ),
                onPress: onTap ?? () {},
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (dotColor != null) ...[
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: dotColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5.5),
                    ],
                    if (inlineCount && count != null)
                      Text.rich(
                        TextSpan(
                          text: label,
                          style: labelStyle,
                          children: [TextSpan(text: ' $count', style: countStyle)],
                        ),
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.fade,
                      )
                    else ...[
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.fade,
                        softWrap: false,
                        style: labelStyle,
                      ),
                      if (count != null) ...[
                        const SizedBox(width: 4),
                        Text(
                          count!,
                          maxLines: 1,
                          softWrap: false,
                          style: countStyle,
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      );
    }
    // HyperOS 体系：无描边超椭圆筛选片 + tertiaryContainer 选中浅蓝底 + MiuixPressable。
    if (AppStyle.isMiuix(context)) {
      final mc = MiuixTheme.of(context).colors;
      final bg = selected ? mc.tertiaryContainer : mc.surfaceContainer;
      final fg = selected ? mc.onTertiaryContainer : mc.onSurfaceSecondary;
      final fontSize = compact ? 11.5 : 12.0;
      final countSize = compact ? 10.5 : 11.0;
      final labelStyle = MiuixTheme.of(context).textStyles.footnote1.copyWith(
        fontSize: fontSize,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
        color: fg,
      );
      final countStyle = TextStyle(
        fontFamily: 'JetBrains Mono',
        fontSize: countSize,
        fontWeight: FontWeight.w600,
        color: fg.withValues(alpha: selected ? 0.92 : 0.65),
      );
      final r = compact ? 10.0 : 12.0;
      return Semantics(
        button: true,
        selected: selected,
        label: count == null ? label : '$label $count',
        child: MiuixPressable(
          onPressed: onTap,
          enabled: onTap != null,
          borderRadius: BorderRadius.circular(r),
          child: Container(
            height: compact ? 27 : 30,
            padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 12),
            decoration: ShapeDecoration(
              color: bg,
              shape: MiuixSquircleBorder(cornerRadius: r),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (dotColor != null) ...[
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5.5),
                ],
                if (inlineCount && count != null)
                  Text.rich(
                    TextSpan(
                      text: label,
                      style: labelStyle,
                      children: [
                        TextSpan(text: ' $count', style: countStyle),
                      ],
                    ),
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                  )
                else ...[
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.fade,
                    softWrap: false,
                    style: labelStyle,
                  ),
                  if (count != null) ...[
                    const SizedBox(width: 4),
                    Text(
                      count!,
                      maxLines: 1,
                      softWrap: false,
                      style: countStyle,
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      );
    }
    final classic = AppStyle.isClassic(context);
    final bg = classic
        ? (selected ? t.primaryContainer : t.card)
        : (selected ? t.primary : t.card);
    final borderColor = classic
        ? (selected ? t.primary.withValues(alpha: 0.40) : t.cardBorder)
        : Colors.transparent;
    final fg = classic
        ? (selected ? t.onPrimaryContainer : t.mutedForeground)
        : (selected ? t.primaryForeground : t.mutedForeground);
    final fontSize = compact ? 11.0 : 11.5;
    final countSize = compact ? 10.0 : 10.5;
    final labelStyle = theme.textTheme.labelMedium?.copyWith(
      fontSize: fontSize,
      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
      color: fg,
    );
    final countStyle = TextStyle(
      fontFamily: 'JetBrains Mono',
      fontSize: countSize,
      fontWeight: FontWeight.w600,
      color: fg.withValues(alpha: selected ? 0.92 : 0.72),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: count == null ? label : '$label $count',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: compact ? 25 : 27,
          padding: EdgeInsets.symmetric(horizontal: compact ? 9 : 10.5),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(AppRadius.full),
            border: classic ? Border.all(color: borderColor, width: 1) : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dotColor != null) ...[
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: (!classic && selected) ? t.primaryForeground : dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5.5),
              ],
              if (inlineCount && count != null)
                Text.rich(
                  TextSpan(
                    text: label,
                    style: labelStyle,
                    children: [
                      TextSpan(text: ' $count', style: countStyle),
                    ],
                  ),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.fade,
                )
              else ...[
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.fade,
                  softWrap: false,
                  style: labelStyle,
                ),
                if (count != null) ...[
                  const SizedBox(width: 4),
                  Text(
                    count!,
                    maxLines: 1,
                    softWrap: false,
                    style: countStyle,
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
