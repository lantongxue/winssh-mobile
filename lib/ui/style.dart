import 'package:flutter/material.dart';

/// 视觉体系（design §7.1 / §7.7）：
/// - [miuix]：默认，flutter_miuix 库原版 HyperOS 观感（超椭圆 / Folme 弹簧 / Miuix 原生组件）。
/// - [forui]：可选，forui 库原版极简设计体系（shadcn/ui Neutral 中性黑白高对比 / 超椭圆 1px 描边 / Forui 原生组件）。
/// - [classic]：可选，FlClash 风格 Material 3（M3 色彩 / 实色面 / tonal 指示器）。
/// 各体系均使用自身原生组件与视觉规范；仅共享公有 ui 包裹 API 与业务流程。
enum VisualStyle { classic, miuix, forui }

/// 经 ThemeExtension 注入当前体系；ui 包裹件据此分支内核（公有 API 不变）。
/// 缺省回退 [VisualStyle.miuix]：未注入体系的裸 MaterialApp 使用 Miuix UI。
class AppStyle extends ThemeExtension<AppStyle> {
  const AppStyle(this.style);

  final VisualStyle style;

  static VisualStyle of(BuildContext context) =>
      Theme.of(context).extension<AppStyle>()?.style ?? VisualStyle.miuix;

  static bool isClassic(BuildContext context) =>
      of(context) == VisualStyle.classic;

  static bool isMiuix(BuildContext context) => of(context) == VisualStyle.miuix;

  static bool isForui(BuildContext context) => of(context) == VisualStyle.forui;

  @override
  AppStyle copyWith({VisualStyle? style}) => AppStyle(style ?? this.style);

  @override
  AppStyle lerp(ThemeExtension<AppStyle>? other, double t) =>
      other is AppStyle && t >= 0.5 ? other : this;
}
