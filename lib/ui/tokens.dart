import 'package:flutter/material.dart';

import 'style.dart';

/// 设计 token 单源（design §7.2）：两视觉体系超集。
///
/// 体系 B「液态玻璃」= iOS 系统默认色（[light]/[dark]，现状保留）；
/// 体系 A「经典」= FlClash 风格 Material 3（[classicLight]/[classicDark]）。
/// 颜色集中在本文件与 [AppSpacing]/[AppRadius]，页面一律引用 token，不写字面值。
/// 深浅两套完整定义，默认跟随系统；终端面恒深（§7.4）。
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
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.secondaryContainer,
    required this.onSecondaryContainer,
    required this.surfaceContainerLow,
    required this.surfaceContainer,
    required this.surfaceContainerHigh,
    required this.surfaceContainerHighest,
    required this.successContainer,
    required this.onSuccessContainer,
    required this.warningContainer,
    required this.onWarningContainer,
    required this.destructiveContainer,
    required this.onDestructiveContainer,
    required this.inverseSurface,
    required this.inverseOnSurface,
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

  /// container / surface 层级 token（§7.2 超集）：经典取 M3 值，玻璃取映射值。
  final Color primaryContainer;
  final Color onPrimaryContainer;
  final Color secondaryContainer;
  final Color onSecondaryContainer;
  final Color surfaceContainerLow;
  final Color surfaceContainer;
  final Color surfaceContainerHigh;
  final Color surfaceContainerHighest;
  final Color successContainer;
  final Color onSuccessContainer;
  final Color warningContainer;
  final Color onWarningContainer;
  final Color destructiveContainer;
  final Color onDestructiveContainer;
  final Color inverseSurface;
  final Color inverseOnSurface;

  /// 按体系 + 外观取 token（§7.7）。
  static AppTokens forStyle(VisualStyle style, Brightness brightness) {
    final isLight = brightness == Brightness.light;
    return switch (style) {
      VisualStyle.classic => isLight ? classicLight : classicDark,
      VisualStyle.glass => isLight ? light : dark,
    };
  }

  // ---- 体系 B「液态玻璃」：iOS 系统默认色（现状保留） ----
  static const AppTokens light = AppTokens(
    background: Color(0xFFF2F2F7), // systemGroupedBackground
    foreground: Color(0xFF000000), // label
    card: Color(0xFFFFFFFF), // secondarySystemGroupedBackground
    popover: Color(0xFFFFFFFF),
    primary: Color(0xFF007AFF), // systemBlue
    primaryForeground: Color(0xFFFFFFFF),
    secondary: Color(0xFFE5E5EA), // systemGray5
    muted: Color(0xFFF2F2F7), // systemGray6
    mutedForeground: Color(0x993C3C43), // secondaryLabel
    accent: Color(0x1A007AFF), // systemBlue 10%
    destructive: Color(0xFFFF3B30), // systemRed
    destructiveForeground: Color(0xFFFFFFFF),
    border: Color(0x493C3C43), // separator
    input: Color(0x493C3C43),
    ring: Color(0xFF007AFF),
    success: Color(0xFF34C759), // systemGreen
    warning: Color(0xFFFF9500), // systemOrange
    terminalBg: Color(0xFF000000),
    terminalFg: Color(0xFFE5E5E5),
    // 玻璃体系 container/surface 映射（§7.7），保证既有页面观感不变。
    primaryContainer: Color(0x1A007AFF),
    onPrimaryContainer: Color(0xFF007AFF),
    secondaryContainer: Color(0xFFE5E5EA),
    onSecondaryContainer: Color(0xFF000000),
    surfaceContainerLow: Color(0xFFFFFFFF),
    surfaceContainer: Color(0xFFE5E5EA),
    surfaceContainerHigh: Color(0xFFFFFFFF),
    surfaceContainerHighest: Color(0xFFE5E5EA),
    successContainer: Color(0x2E34C759),
    onSuccessContainer: Color(0xFF34C759),
    warningContainer: Color(0x2EFF9500),
    onWarningContainer: Color(0xFFFF9500),
    destructiveContainer: Color(0x2EFF3B30),
    onDestructiveContainer: Color(0xFFFF3B30),
    inverseSurface: Color(0xFF000000),
    inverseOnSurface: Color(0xFFF2F2F7),
  );

  static const AppTokens dark = AppTokens(
    background: Color(0xFF000000), // systemGroupedBackground
    foreground: Color(0xFFFFFFFF), // label
    card: Color(0xFF1C1C1E), // secondarySystemGroupedBackground
    popover: Color(0xFF2C2C2E),
    primary: Color(0xFF0A84FF), // systemBlue (dark)
    primaryForeground: Color(0xFFFFFFFF),
    secondary: Color(0xFF2C2C2E), // systemGray5
    muted: Color(0xFF1C1C1E), // systemGray6
    mutedForeground: Color(0x99EBEBF5), // secondaryLabel
    accent: Color(0x260A84FF), // systemBlue 15%
    destructive: Color(0xFFFF453A), // systemRed (dark)
    destructiveForeground: Color(0xFFFFFFFF),
    border: Color(0x99545458), // separator
    input: Color(0x99545458),
    ring: Color(0xFF0A84FF),
    success: Color(0xFF30D158), // systemGreen (dark)
    warning: Color(0xFFFF9F0A), // systemOrange (dark)
    terminalBg: Color(0xFF000000),
    terminalFg: Color(0xFFE5E5E5),
    primaryContainer: Color(0x260A84FF),
    onPrimaryContainer: Color(0xFF0A84FF),
    secondaryContainer: Color(0xFF2C2C2E),
    onSecondaryContainer: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFF1C1C1E),
    surfaceContainer: Color(0xFF2C2C2E),
    surfaceContainerHigh: Color(0xFF2C2C2E),
    surfaceContainerHighest: Color(0xFF2C2C2E),
    successContainer: Color(0x2E30D158),
    onSuccessContainer: Color(0xFF30D158),
    warningContainer: Color(0x2EFF9F0A),
    onWarningContainer: Color(0xFFFF9F0A),
    destructiveContainer: Color(0x2EFF453A),
    onDestructiveContainer: Color(0xFFFF453A),
    inverseSurface: Color(0xFFFFFFFF),
    inverseOnSurface: Color(0xFF000000),
  );

  // ---- 体系 A「经典」（默认）：FlClash 风格 Material 3 ----
  static const AppTokens classicLight = AppTokens(
    background: Color(0xFFF8F9FF), // surface
    foreground: Color(0xFF191C20), // onSurface
    card: Color(0xFFFFFFFF), // surfaceContainerLowest
    popover: Color(0xFFE6E8EE), // surfaceContainerHigh
    primary: Color(0xFF0061A4), // M3 蓝（非品牌色）
    primaryForeground: Color(0xFFFFFFFF), // onPrimary
    secondary: Color(0xFFD7E3F7), // secondaryContainer
    muted: Color(0xFFE1E2E9), // surfaceContainerHighest
    mutedForeground: Color(0xFF43474E), // onSurfaceVariant
    accent: Color(0xFFD7E3F7), // 选中 tonal
    destructive: Color(0xFFBA1A1A), // error
    destructiveForeground: Color(0xFFFFFFFF), // onError
    border: Color(0xFFC3C7CF), // outlineVariant
    input: Color(0xFF73777F), // outline
    ring: Color(0xFF0061A4),
    success: Color(0xFF386A20), // M3 绿
    warning: Color(0xFF8B5000), // M3 琥珀
    terminalBg: Color(0xFF000000),
    terminalFg: Color(0xFFE5E5E5),
    primaryContainer: Color(0xFFD1E4FF),
    onPrimaryContainer: Color(0xFF001D36),
    secondaryContainer: Color(0xFFD7E3F7),
    onSecondaryContainer: Color(0xFF101C2B),
    surfaceContainerLow: Color(0xFFF2F3FA),
    surfaceContainer: Color(0xFFECEDF4),
    surfaceContainerHigh: Color(0xFFE6E8EE),
    surfaceContainerHighest: Color(0xFFE1E2E9),
    successContainer: Color(0xFFB7F397),
    onSuccessContainer: Color(0xFF042100),
    warningContainer: Color(0xFFFFDCBE),
    onWarningContainer: Color(0xFF2D1600),
    destructiveContainer: Color(0xFFFFDAD6),
    onDestructiveContainer: Color(0xFF410002),
    inverseSurface: Color(0xFF2E3035),
    inverseOnSurface: Color(0xFFF0F0F7),
  );

  static const AppTokens classicDark = AppTokens(
    background: Color(0xFF111318), // surface
    foreground: Color(0xFFE1E2E9), // onSurface
    card: Color(0xFF1D2024), // surfaceContainer
    popover: Color(0xFF272A2F), // surfaceContainerHigh
    primary: Color(0xFF9ECAFF), // M3 蓝 (dark)
    primaryForeground: Color(0xFF003258), // onPrimary
    secondary: Color(0xFF3B4858), // secondaryContainer
    muted: Color(0xFF32353A), // surfaceContainerHighest
    mutedForeground: Color(0xFFC3C7CF), // onSurfaceVariant
    accent: Color(0xFF3B4858),
    destructive: Color(0xFFFFB4AB), // error (dark)
    destructiveForeground: Color(0xFF690005), // onError
    border: Color(0xFF43474E), // outlineVariant
    input: Color(0xFF8D9199), // outline
    ring: Color(0xFF9ECAFF),
    success: Color(0xFF9DD67D), // M3 绿 (dark)
    warning: Color(0xFFFFB870), // M3 琥珀 (dark)
    terminalBg: Color(0xFF000000),
    terminalFg: Color(0xFFE5E5E5),
    primaryContainer: Color(0xFF00497D),
    onPrimaryContainer: Color(0xFFD1E4FF),
    secondaryContainer: Color(0xFF3B4858),
    onSecondaryContainer: Color(0xFFD7E3F7),
    surfaceContainerLow: Color(0xFF191C20),
    surfaceContainer: Color(0xFF1D2024),
    surfaceContainerHigh: Color(0xFF272A2F),
    surfaceContainerHighest: Color(0xFF32353A),
    successContainer: Color(0xFF205107),
    onSuccessContainer: Color(0xFFB7F397),
    warningContainer: Color(0xFF6A3C00),
    onWarningContainer: Color(0xFFFFDCBE),
    destructiveContainer: Color(0xFF93000A),
    onDestructiveContainer: Color(0xFFFFDAD6),
    inverseSurface: Color(0xFFE1E2E9),
    inverseOnSurface: Color(0xFF2E3035),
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
    Color? primaryContainer,
    Color? onPrimaryContainer,
    Color? secondaryContainer,
    Color? onSecondaryContainer,
    Color? surfaceContainerLow,
    Color? surfaceContainer,
    Color? surfaceContainerHigh,
    Color? surfaceContainerHighest,
    Color? successContainer,
    Color? onSuccessContainer,
    Color? warningContainer,
    Color? onWarningContainer,
    Color? destructiveContainer,
    Color? onDestructiveContainer,
    Color? inverseSurface,
    Color? inverseOnSurface,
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
      primaryContainer: primaryContainer ?? this.primaryContainer,
      onPrimaryContainer: onPrimaryContainer ?? this.onPrimaryContainer,
      secondaryContainer: secondaryContainer ?? this.secondaryContainer,
      onSecondaryContainer: onSecondaryContainer ?? this.onSecondaryContainer,
      surfaceContainerLow: surfaceContainerLow ?? this.surfaceContainerLow,
      surfaceContainer: surfaceContainer ?? this.surfaceContainer,
      surfaceContainerHigh: surfaceContainerHigh ?? this.surfaceContainerHigh,
      surfaceContainerHighest:
          surfaceContainerHighest ?? this.surfaceContainerHighest,
      successContainer: successContainer ?? this.successContainer,
      onSuccessContainer: onSuccessContainer ?? this.onSuccessContainer,
      warningContainer: warningContainer ?? this.warningContainer,
      onWarningContainer: onWarningContainer ?? this.onWarningContainer,
      destructiveContainer: destructiveContainer ?? this.destructiveContainer,
      onDestructiveContainer:
          onDestructiveContainer ?? this.onDestructiveContainer,
      inverseSurface: inverseSurface ?? this.inverseSurface,
      inverseOnSurface: inverseOnSurface ?? this.inverseOnSurface,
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
      primaryContainer: Color.lerp(primaryContainer, other.primaryContainer, t)!,
      onPrimaryContainer: Color.lerp(
        onPrimaryContainer,
        other.onPrimaryContainer,
        t,
      )!,
      secondaryContainer: Color.lerp(
        secondaryContainer,
        other.secondaryContainer,
        t,
      )!,
      onSecondaryContainer: Color.lerp(
        onSecondaryContainer,
        other.onSecondaryContainer,
        t,
      )!,
      surfaceContainerLow: Color.lerp(
        surfaceContainerLow,
        other.surfaceContainerLow,
        t,
      )!,
      surfaceContainer: Color.lerp(surfaceContainer, other.surfaceContainer, t)!,
      surfaceContainerHigh: Color.lerp(
        surfaceContainerHigh,
        other.surfaceContainerHigh,
        t,
      )!,
      surfaceContainerHighest: Color.lerp(
        surfaceContainerHighest,
        other.surfaceContainerHighest,
        t,
      )!,
      successContainer: Color.lerp(successContainer, other.successContainer, t)!,
      onSuccessContainer: Color.lerp(
        onSuccessContainer,
        other.onSuccessContainer,
        t,
      )!,
      warningContainer: Color.lerp(warningContainer, other.warningContainer, t)!,
      onWarningContainer: Color.lerp(
        onWarningContainer,
        other.onWarningContainer,
        t,
      )!,
      destructiveContainer: Color.lerp(
        destructiveContainer,
        other.destructiveContainer,
        t,
      )!,
      onDestructiveContainer: Color.lerp(
        onDestructiveContainer,
        other.onDestructiveContainer,
        t,
      )!,
      inverseSurface: Color.lerp(inverseSurface, other.inverseSurface, t)!,
      inverseOnSurface: Color.lerp(inverseOnSurface, other.inverseOnSurface, t)!,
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
/// 其余为组件派生档。经典体系扩展 xl=20 / xxl=28（M3 对话框/弹层）。
/// dock 胶囊圆角由 GlassTabBar.bottom 玻璃 platter 自持（玻璃体系）。
abstract final class AppRadius {
  static const double xs = 4;
  static const double sm = 6;
  static const double md = 8;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 28;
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
