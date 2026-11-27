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
    Color(0xFF38BDF8),
    Color(0xFF3B82F6),
    Color(0xFF8B5CF6),
  ];

  static const AppTokens light = AppTokens(
    background: Color(0xFFF8FAFC),
    foreground: Color(0xFF0F172A),
    card: Color(0xFFFFFFFF),
    popover: Color(0xFFFFFFFF),
    primary: Color(0xFF3B82F6),
    primaryForeground: Color(0xFFFFFFFF),
    secondary: Color(0xFFF1F5F9),
    muted: Color(0xFFF1F5F9),
    mutedForeground: Color(0xFF64748B),
    accent: Color(0xFFEFF6FF),
    destructive: Color(0xFFDC2626),
    destructiveForeground: Color(0xFFFFFFFF),
    border: Color(0xFFE2E8F0),
    input: Color(0xFFE2E8F0),
    ring: Color(0xFF3B82F6),
    success: Color(0xFF16A34A),
    warning: Color(0xFFD97706),
    terminalBg: Color(0xFF050B18),
    terminalFg: Color(0xFFD6D9E0),
  );

  static const AppTokens dark = AppTokens(
    background: Color(0xFF0A1122),
    foreground: Color(0xFFF1F5F9),
    card: Color(0xFF101A30),
    popover: Color(0xFF16223C),
    primary: Color(0xFF38BDF8),
    primaryForeground: Color(0xFF082F49),
    secondary: Color(0xFF1B2740),
    muted: Color(0xFF1B2740),
    mutedForeground: Color(0xFF94A3B8),
    accent: Color(0xFF1E2A4A),
    destructive: Color(0xFFF87171),
    destructiveForeground: Color(0xFF450A0A),
    border: Color(0x1AFFFFFF),
    input: Color(0x26FFFFFF),
    ring: Color(0xFF38BDF8),
    success: Color(0xFF4ADE80),
    warning: Color(0xFFFBBF24),
    terminalBg: Color(0xFF050B18),
    terminalFg: Color(0xFFD6D9E0),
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
      primaryForeground:
          Color.lerp(primaryForeground, other.primaryForeground, t)!,
      secondary: Color.lerp(secondary, other.secondary, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      mutedForeground:
          Color.lerp(mutedForeground, other.mutedForeground, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      destructive: Color.lerp(destructive, other.destructive, t)!,
      destructiveForeground:
          Color.lerp(destructiveForeground, other.destructiveForeground, t)!,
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
/// dock 胶囊 32 为 §7.5 明确规格；其余为组件派生档。
abstract final class AppRadius {
  static const double xs = 4;
  static const double sm = 6;
  static const double md = 8;
  static const double lg = 16;
  static const double dock = 32;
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