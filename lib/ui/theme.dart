import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'style.dart';
import 'tokens.dart';

/// Liquid Glass 全局主题：完全采用库默认光学（`GlassThemeData()` = ios27）。
/// 明暗两套由 wrap 的 brightnessResolver 跟随 App 主题；玻璃 accent 交
/// Cupertino 系统蓝（CupertinoTheme.primaryColor），不再注入品牌色。
GlassThemeData buildGlassTheme() => const GlassThemeData();

/// 双端同一 ThemeData：系统字体（不设 fontFamily）+ 体系 token。
/// [style] 缺省 glass（旧调用点/裸测试回归）；App 根按设置注入 classic/glass。
/// 经典体系用完整 M3 ColorScheme 驱动 Material 组件（双端同源渲染）；
/// 玻璃体系仅颜色桥接，组件观感交 Glass / Cupertino 默认。
ThemeData buildAppTheme(
  Brightness brightness, {
  VisualStyle style = VisualStyle.glass,
}) {
  final t = AppTokens.forStyle(style, brightness);
  final base = ThemeData(brightness: brightness, useMaterial3: true);
  // 仅着色，字号/字重/字体交系统默认（原生观感）。
  final textTheme = base.textTheme.apply(
    bodyColor: t.foreground,
    displayColor: t.foreground,
  );

  final colorScheme = style == VisualStyle.classic
      ? ColorScheme(
          brightness: brightness,
          primary: t.primary,
          onPrimary: t.primaryForeground,
          primaryContainer: t.primaryContainer,
          onPrimaryContainer: t.onPrimaryContainer,
          secondary: t.secondary,
          onSecondary: t.onSecondaryContainer,
          secondaryContainer: t.secondaryContainer,
          onSecondaryContainer: t.onSecondaryContainer,
          surface: t.background,
          onSurface: t.foreground,
          surfaceContainerLowest: t.card,
          surfaceContainerLow: t.surfaceContainerLow,
          surfaceContainer: t.surfaceContainer,
          surfaceContainerHigh: t.surfaceContainerHigh,
          surfaceContainerHighest: t.surfaceContainerHighest,
          onSurfaceVariant: t.mutedForeground,
          outline: t.input,
          outlineVariant: t.border,
          error: t.destructive,
          onError: t.destructiveForeground,
          errorContainer: t.destructiveContainer,
          onErrorContainer: t.onDestructiveContainer,
          inverseSurface: t.inverseSurface,
          onInverseSurface: t.inverseOnSurface,
        )
      // primary 桥接 GlassDialog 等默认 accent → 系统蓝（token）。
      : base.colorScheme.copyWith(
          primary: t.primary,
          onPrimary: t.primaryForeground,
          secondary: t.secondary,
          onSecondary: t.foreground,
          surface: t.card,
          onSurface: t.foreground,
          onSurfaceVariant: t.mutedForeground,
          error: t.destructive,
          onError: t.destructiveForeground,
          outline: t.border,
          outlineVariant: t.input,
        );

  return base.copyWith(
    scaffoldBackgroundColor: t.background,
    colorScheme: colorScheme,
    textTheme: textTheme,
    dividerTheme: DividerThemeData(color: t.border, thickness: 1, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: t.foreground,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      systemOverlayStyle: brightness == Brightness.light
          ? SystemUiOverlayStyle.dark
          : SystemUiOverlayStyle.light,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: t.primary,
      selectionColor: t.primary.withValues(alpha: 0.25),
      selectionHandleColor: t.primary,
    ),
    extensions: [t, AppStyle(style)],
  );
}

/// 终端 ANSI 16 色固定 VS Code 调色板（§7.4 / CLAUDE.md），深底设计、恒深。
/// 供 xterm TerminalTheme 使用（27 色，含搜索高亮派生）。
abstract final class TerminalPalette {
  static const Color background = Color(0xFF000000); // terminal-bg token
  static const Color foreground = Color(0xFFE5E5E5); // terminal-fg token
  static const Color cursor = Color(0xFF007AFF); // systemBlue
  static const Color selection = Color(0x40007AFF);

  static const Color black = Color(0xFF000000);
  static const Color red = Color(0xFFCD3131);
  static const Color green = Color(0xFF0DBC79);
  static const Color yellow = Color(0xFFE5E510);
  static const Color blue = Color(0xFF2472C8);
  static const Color magenta = Color(0xFFBC3FBC);
  static const Color cyan = Color(0xFF11A8CD);
  static const Color white = Color(0xFFE5E5E5);
  static const Color brightBlack = Color(0xFF666666);
  static const Color brightRed = Color(0xFFF14C4C);
  static const Color brightGreen = Color(0xFF23D18B);
  static const Color brightYellow = Color(0xFFF5F543);
  static const Color brightBlue = Color(0xFF3B8EEA);
  static const Color brightMagenta = Color(0xFFD670D6);
  static const Color brightCyan = Color(0xFF29B8DB);
  static const Color brightWhite = Color(0xFFFFFFFF);
}