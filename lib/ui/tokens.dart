import 'package:flutter/material.dart';

/// 设计 token 单源（design-v1.md §7.2）。
///
/// 硬规则：全部颜色/圆角/间距只允许出现在本文件与 [AppSpacing]/[AppRadius]，
/// 页面一律引用 token，不写字面值。深浅两套完整定义，默认跟随系统。
class AppTokens extends ThemeExtension<AppTokens> {
  const AppTokens({
    required this.background,
    required this.foreground,
    required this.card,
    required this.popover,
    required this.primary,
    required this.primaryForeground,
    required this.secondary,
    required this.muted,
    required this.mutedForeground,
    required this.accent,
    required this.destructive,
    required this.destructiveForeground,
    required this.border,
    required this.input,
    required this.ring,
    required this.success,
    required this.warning,
    required this.terminalBg,
    required this.terminalFg,
  });

  final Color background;
  final Color foreground;
  final Color card;
  final Color popover;
  final Color primary;
  final Color primaryForeground;
  final Color secondary;
  final Color muted;
  final Color mutedForeground;
  final Color accent;
  final Color destructive;
  final Color destructiveForeground;
  final Color border;
  final Color input;
  final Color ring;
  final Color success;
  final Color warning;

  /// 终端面恒深（§7.4），两种外观同值。
  final Color terminalBg;
  final Color terminalFg;

  /// 品牌签名渐变（仅 logo / 品牌时刻，日常控件一律实色）。
  static const List<Color> brandGradient = [
    Color(0xFF2DBFA6),
    Color(0xFF26A69A),
    Color(0xFF7C6FCF),
  ];

  static const AppTokens light = AppTokens(
    background: Color(0xFFF7F8F6), // 微暖灰白，不冷
    foreground: Color(0xFF1C1E1A), // 暖近黑
    card: Color(0xFFFFFFFF),
    popover: Color(0xFFFFFFFF),
    primary: Color(0xFF1A8A78), // 深青绿：护眼、低饱和、高可读
    primaryForeground: Color(0xFFFFFFFF),
    secondary: Color(0xFFF0F2EE), // 暖浅灰
    muted: Color(0xFFF0F2EE),
    mutedForeground: Color(0xFF6B7066), // 暖中灰
    accent: Color(0xFFE8F5F1), // 青绿微染
    destructive: Color(0xFFC84B4B), // 降饱和红
    destructiveForeground: Color(0xFFFFFFFF),
    border: Color(0xFFE0E2DC),
    input: Color(0xFFE0E2DC),
    ring: Color(0xFF1A8A78),
    success: Color(0xFF2E8B57),
    warning: Color(0xFFCC8822),
    terminalBg: Color(0xFF1A1B18), // 暖深灰（与 UI 同色系）
    terminalFg: Color(0xFFD4D6CE),
  );

  static const AppTokens dark = AppTokens(
    background: Color(0xFF141513), // 暖近黑（非纯黑，减眩光）
    foreground: Color(0xFFE0E2DB), // 暖白
    card: Color(0xFF1E201C),
    popover: Color(0xFF282A25),
    primary: Color(0xFF3DBFA6), // 中亮度青绿：暗色底上柔和不刺眼
    primaryForeground: Color(0xFF0D2823),
    secondary: Color(0xFF282A25),
    muted: Color(0xFF282A25),
    mutedForeground: Color(0xFF8B9088),
    accent: Color(0xFF2A332E), // 青绿微染深色
    destructive: Color(0xFFE06B6B),
    destructiveForeground: Color(0xFF3A1212),
    border: Color(0x1AFFFFFF),
    input: Color(0x26FFFFFF),
    ring: Color(0xFF3DBFA6),
    success: Color(0xFF56C788),
    warning: Color(0xFFE0A946),
    terminalBg: Color(0xFF1A1B18),
    terminalFg: Color(0xFFD4D6CE),
  );

  static AppTokens of(BuildContext context) =>
      Theme.of(context).extension<AppTokens>() ?? AppTokens.light;

  @override
  AppTokens copyWith({
    Color? background,
    Color? foreground,
    Color? card,
    Color? popover,
    Color? primary,
    Color? primaryForeground,
    Color? secondary,
    Color? muted,
    Color? mutedForeground,
    Color? accent,
    Color? destructive,
    Color? destructiveForeground,
    Color? border,
    Color? input,
    Color? ring,
    Color? success,
    Color? warning,
    Color? terminalBg,
    Color? terminalFg,
  }) {
    return AppTokens(
      background: background ?? this.background,
      foreground: foreground ?? this.foreground,
      card: card ?? this.card,
      popover: popover ?? this.popover,
      primary: primary ?? this.primary,
      primaryForeground: primaryForeground ?? this.primaryForeground,
      secondary: secondary ?? this.secondary,
      muted: muted ?? this.muted,
      mutedForeground: mutedForeground ?? this.mutedForeground,
      accent: accent ?? this.accent,
      destructive: destructive ?? this.destructive,
      destructiveForeground:
          destructiveForeground ?? this.destructiveForeground,
      border: border ?? this.border,
      input: input ?? this.input,
      ring: ring ?? this.ring,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      terminalBg: terminalBg ?? this.terminalBg,
      terminalFg: terminalFg ?? this.terminalFg,
    );
  }

  @override
  AppTokens lerp(ThemeExtension<AppTokens>? other, double t) {
    if (other is! AppTokens) return this;
    return AppTokens(
      background: Color.lerp(background, other.background, t)!,
      foreground: Color.lerp(foreground, other.foreground, t)!,
      card: Color.lerp(card, other.card, t)!,
      popover: Color.lerp(popover, other.popover, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      primaryForeground: Color.lerp(
        primaryForeground,
        other.primaryForeground,
        t,
      )!,
      secondary: Color.lerp(secondary, other.secondary, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      mutedForeground: Color.lerp(mutedForeground, other.mutedForeground, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      destructive: Color.lerp(destructive, other.destructive, t)!,
      destructiveForeground: Color.lerp(
        destructiveForeground,
        other.destructiveForeground,
        t,
      )!,
      border: Color.lerp(border, other.border, t)!,
      input: Color.lerp(input, other.input, t)!,
      ring: Color.lerp(ring, other.ring, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      terminalBg: Color.lerp(terminalBg, other.terminalBg, t)!,
      terminalFg: Color.lerp(terminalFg, other.terminalFg, t)!,
    );
  }
}

/// 间距阶（§7.3）：4 / 8 / 12 / 16 / 24 / 32。
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

/// 圆角 token：基准 8（§7.2，移动端触控较桌面 6 放宽一档）；
/// 其余为组件派生档。dock 胶囊圆角由 GlassTabBar.bottom 玻璃 platter 自持。
abstract final class AppRadius {
  static const double xs = 4;
  static const double sm = 6;
  static const double md = 8;
  static const double lg = 16;
  static const double full = 999;
}

/// 字号阶（§7.3）：11 / 13 / 15 / 17 / 22。
abstract final class AppFontSize {
  static const double caption = 11;
  static const double secondary = 13;
  static const double body = 15;
  static const double title = 17;
  static const double largeTitle = 22;
}

/// 图标三档（§7.3）。
abstract final class AppIconSize {
  static const double sm = 16;
  static const double md = 20;
  static const double lg = 24;
}

/// 形态断点（§4.1）：宽度 < 600 为紧凑壳（手机 / 平板窄分屏）。
abstract final class AppBreakpoints {
  static const double regular = 600;
}

/// 动效时长（§7.3）：列表增删 150–200ms、状态点 200ms；
/// dock 胶囊滑动 / tab 内容切换 200ms；
/// reduceMotion 时全部直切（[motionMs] 统一处理）。
abstract final class AppMotion {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration normal = Duration(milliseconds: 200);

  /// 统一缓动：滑入/滑动类动效减速收尾，双端同源。
  static const Curve curve = Curves.easeOutCubic;

  /// tab 内容切换的水平滑入幅度（相对内容宽度的比例）。
  static const double tabSlideFraction = 0.03;

  static Duration of(BuildContext context, Duration duration) {
    return MediaQuery.maybeOf(context)?.disableAnimations == true
        ? Duration.zero
        : duration;
  }
}

extension AppTokensContext on BuildContext {
  AppTokens get tokens => AppTokens.of(this);
}
