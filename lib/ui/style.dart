import 'package:flutter/material.dart';

/// 视觉体系（design §7.1 / §7.7）：
/// - [classic]：默认，FlClash 风格 Material 3（M3 色彩 / 实色面 / tonal 指示器）。
/// - [glass]：可选，liquid_glass_widgets 库默认观感（iOS 系统色）。
/// - [miuix]：可选，flutter_miuix 库原版 HyperOS 观感（超椭圆 / Folme 弹簧 / Miuix 原生组件）。
/// 三体系各用自身原生组件与视觉规范；仅共享公有 ui 包裹 API 与业务流程。
enum VisualStyle { classic, glass, miuix }

/// 经 ThemeExtension 注入当前体系；ui 包裹件据此分支内核（公有 API 不变）。
/// 缺省回退 [VisualStyle.glass]：未注入体系的裸 MaterialApp / 旧测试保持玻璃观感。
class AppStyle extends ThemeExtension<AppStyle> {
  const AppStyle(this.style);

  final VisualStyle style;

  static VisualStyle of(BuildContext context) =>
      Theme.of(context).extension<AppStyle>()?.style ?? VisualStyle.glass;

  static bool isClassic(BuildContext context) =>
      of(context) == VisualStyle.classic;

  static bool isGlass(BuildContext context) => of(context) == VisualStyle.glass;

  static bool isMiuix(BuildContext context) => of(context) == VisualStyle.miuix;

  @override
  AppStyle copyWith({VisualStyle? style}) => AppStyle(style ?? this.style);

  @override
  AppStyle lerp(ThemeExtension<AppStyle>? other, double t) => this;
}
