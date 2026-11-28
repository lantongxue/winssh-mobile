import 'package:flutter/material.dart';

/// 视觉体系（design §7.1 / §7.7）：
/// - [classic]：默认，FlClash 风格 Material 3（M3 色彩 / 实色面 / tonal 指示器）。
/// - [glass]：可选，liquid_glass_widgets 库默认观感（iOS 系统色）。
/// 两体系同一布局 / 导航 / 手势；仅 token 取值与 ui 件内核分支不同。
enum VisualStyle { classic, glass }

/// 经 ThemeExtension 注入当前体系；ui 包裹件据此分支内核（公有 API 不变）。
/// 缺省回退 [VisualStyle.glass]：未注入体系的裸 MaterialApp / 旧测试保持玻璃观感。
class AppStyle extends ThemeExtension<AppStyle> {
  const AppStyle(this.style);

  final VisualStyle style;

  static VisualStyle of(BuildContext context) =>
      Theme.of(context).extension<AppStyle>()?.style ?? VisualStyle.glass;

  static bool isClassic(BuildContext context) =>
      of(context) == VisualStyle.classic;

  @override
  AppStyle copyWith({VisualStyle? style}) => AppStyle(style ?? this.style);

  @override
  AppStyle lerp(ThemeExtension<AppStyle>? other, double t) => this;
}
