import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:xterm/xterm.dart' show TerminalTheme;

import 'style.dart';
import 'terminal_schemes.dart';
import 'tokens.dart';

/// 桌面端系统字体栈（跨平台一致性第 3 条：UI 用系统字体）。
/// 不设 fontFamily 时引擎在 Windows/Linux 的默认回退会落到宋体等
/// 点阵/旧字形，小字号边缘不平滑；这里显式指定各平台系统 UI 字体与
/// 平滑的 CJK 回退。移动端保持 null = 引擎系统默认（SF Pro / Roboto），
/// 不改变出货平台观感。
abstract final class SystemFonts {
  /// UI 正文主字体：Windows = Segoe UI，Linux = fontconfig 默认 sans。
  static String? get uiFamily => switch (defaultTargetPlatform) {
    TargetPlatform.windows => 'Segoe UI',
    TargetPlatform.linux => 'sans-serif',
    _ => null,
  };

  /// UI 的 CJK / 符号回退（均为轮廓字体，小字号平滑）。
  static List<String>? get uiFallback => switch (defaultTargetPlatform) {
    TargetPlatform.windows => const [
      'Microsoft YaHei UI',
      'Microsoft YaHei',
      'Segoe UI Emoji',
      'Segoe UI Symbol',
    ],
    TargetPlatform.linux => const [
      'Noto Sans CJK SC',
      'Source Han Sans SC',
      'WenQuanYi Micro Hei',
      'Noto Color Emoji',
      'sans-serif',
    ],
    _ => null,
  };

  /// 终端 CJK 回退：主字体仍是内嵌 JetBrains Mono，仅补齐桌面端
  /// 缺失的 CJK 字形（xterm 默认表里的 Noto Sans Mono CJK  Windows 没有）。
  static List<String>? get terminalFallback => switch (defaultTargetPlatform) {
    TargetPlatform.windows => const [
      'Consolas',
      'Microsoft YaHei UI',
      'Microsoft YaHei',
      'Segoe UI Emoji',
      'monospace',
    ],
    TargetPlatform.linux => const [
      'Noto Sans Mono CJK SC',
      'Noto Sans CJK SC',
      'Source Han Sans SC',
      'WenQuanYi Micro Hei',
      'DejaVu Sans Mono',
      'monospace',
    ],
    _ => null,
  };
}

/// Liquid Glass 全局主题：采用库校准的 iOS 27 光学（[GlassThemeVariant.ios27Light] /
/// [GlassThemeVariant.ios27Dark] + [GlassGlowColors.fallback]），不覆写全局 quality
/// （null = 各组件按职责分档：Dock / Sheet / Dialog / Menu / Toast / Switch /
/// Slider / Segmented 走 native premium 折射与磨砂，常规按钮/输入框走 standard，
/// 实色卡内由 AppSolidScope 降零着色器 solid），并由根部 GlassAdaptiveScope
/// （frostStep: true）按实测帧耗时自动护航 120Hz。
GlassThemeData buildGlassTheme() => const GlassThemeData.ios27();

/// 确保子树拥有与当前 [Theme] 亮度同步的 [MiuixTheme]。
/// [WinSshApp] 根部已全局注入；页面骨架 / 独立组件测试若缺少祖先或明暗不同步，
/// 由本桥接兜底补齐原版 [MiuixThemeData.of]，零颜色篡改。
class MiuixThemeBridge extends StatelessWidget {
  const MiuixThemeBridge({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final boldText = MediaQuery.maybeBoldTextOf(context) ?? false;
    final adj = boldText ? 100 : 0;
    final existing = MiuixTheme.maybeOf(context);
    if (existing != null &&
        existing.brightness == brightness &&
        existing.fontWeightAdjustment == adj) {
      return child;
    }
    return MiuixTheme(
      data: MiuixThemeData.of(brightness, fontWeightAdjustment: adj),
      child: child,
    );
  }
}

/// 双端同一 ThemeData：系统字体 + 体系 token（桌面端字体栈见 [SystemFonts]）。
/// [style] 缺省 glass（旧调用点/裸测试回归）；App 根按设置注入 classic/glass/miuix。
/// 经典体系用完整 M3 ColorScheme 驱动 Material 组件；
/// 玻璃体系仅颜色桥接，组件观感交 Glass / Cupertino 默认；
/// HyperOS 体系直接使用 flutter_miuix 原版 [lightColorScheme]/[darkColorScheme] 驱动。
ThemeData buildAppTheme(
  Brightness brightness, {
  VisualStyle style = VisualStyle.glass,
}) {
  final t = AppTokens.forStyle(style, brightness);
  final base = ThemeData(brightness: brightness, useMaterial3: true);
  // 仅着色，字号/字重交系统默认（原生观感）；桌面端显式系统字体栈，
  // 避免引擎默认回退落到点阵宋体（移动端 null = 不干预）。
  final textTheme = base.textTheme.apply(
    bodyColor: t.foreground,
    displayColor: t.foreground,
    fontFamily: SystemFonts.uiFamily,
    fontFamilyFallback: SystemFonts.uiFallback,
  );

  final ColorScheme colorScheme;
  if (style == VisualStyle.classic) {
    colorScheme = ColorScheme(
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
    );
  } else if (style == VisualStyle.miuix) {
    // 遵循 flutter_miuix 官方推荐：以 MiuixColors 原版色表桥接 Material ColorScheme。
    final mc = brightness == Brightness.dark
        ? darkColorScheme()
        : lightColorScheme();
    colorScheme = ColorScheme.fromSeed(
      seedColor: mc.primary,
      brightness: brightness,
    ).copyWith(
      primary: mc.primary,
      onPrimary: mc.onPrimary,
      primaryContainer: mc.tertiaryContainer,
      onPrimaryContainer: mc.onTertiaryContainer,
      secondary: mc.secondary,
      onSecondary: mc.onSecondary,
      secondaryContainer: mc.secondaryVariant,
      onSecondaryContainer: mc.onSecondaryVariant,
      surface: mc.surface,
      onSurface: mc.onSurface,
      surfaceContainer: mc.surfaceContainer,
      surfaceContainerHigh: mc.surfaceContainerHigh,
      surfaceContainerHighest: mc.surfaceContainerHighest,
      onSurfaceVariant: mc.onSurfaceVariantSummary,
      outline: mc.outline,
      outlineVariant: mc.dividerLine,
      error: mc.error,
      onError: mc.onError,
      errorContainer: mc.errorContainer,
      onErrorContainer: mc.onErrorContainer,
    );
  } else {
    // primary 桥接 GlassDialog 等默认 accent → 系统蓝（token）。
    colorScheme = base.colorScheme.copyWith(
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
  }

  return base.copyWith(
    scaffoldBackgroundColor: t.background,
    colorScheme: colorScheme,
    textTheme: textTheme,
    dividerTheme: DividerThemeData(
      color: t.border,
      thickness: style == VisualStyle.miuix ? 0.75 : 1,
      space: style == VisualStyle.miuix ? 0.75 : 1,
    ),
    switchTheme: style == VisualStyle.classic
        ? SwitchThemeData(
            thumbColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.selected)) {
                return t.primaryForeground;
              }
              return t.mutedForeground;
            }),
            trackColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.selected)) return t.teal;
              return t.muted;
            }),
            trackOutlineColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.selected)) {
                return Colors.transparent;
              }
              return t.border;
            }),
          )
        : null,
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

/// 终端默认档（未挑配色方案时）：VS Code Dark+ 调色板（§7.4 / CLAUDE.md），
/// 深底设计、两种外观下恒深。用户挑定的方案见 terminal_schemes.dart。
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

/// xterm 终端主题：挑定方案（[scheme]）用方案整份色表，界面明暗不参与；
/// 未挑（null）走默认档 VS Code Dark+（恒深，§7.4）。
/// 选中洗色与搜索高亮是界面提示而非程序输出，不随方案走（桌面端同决策），
/// 仍取 token / 默认档派生。
TerminalTheme buildTerminalTheme(AppTokens t, {TerminalScheme? scheme}) {
  final ansi = scheme?.ansi16;
  final foreground = scheme?.foreground ?? TerminalPalette.foreground;
  return TerminalTheme(
    cursor: scheme?.cursor ?? TerminalPalette.cursor,
    selectionCursor: scheme?.cursor ?? TerminalPalette.cursor,
    selection: TerminalPalette.selection,
    foreground: foreground,
    background: scheme?.background ?? TerminalPalette.background,
    black: ansi?[0] ?? TerminalPalette.black,
    white: ansi?[7] ?? TerminalPalette.white,
    red: ansi?[1] ?? TerminalPalette.red,
    green: ansi?[2] ?? TerminalPalette.green,
    yellow: ansi?[3] ?? TerminalPalette.yellow,
    blue: ansi?[4] ?? TerminalPalette.blue,
    magenta: ansi?[5] ?? TerminalPalette.magenta,
    cyan: ansi?[6] ?? TerminalPalette.cyan,
    brightBlack: ansi?[8] ?? TerminalPalette.brightBlack,
    brightRed: ansi?[9] ?? TerminalPalette.brightRed,
    brightGreen: ansi?[10] ?? TerminalPalette.brightGreen,
    brightYellow: ansi?[11] ?? TerminalPalette.brightYellow,
    brightBlue: ansi?[12] ?? TerminalPalette.brightBlue,
    brightMagenta: ansi?[13] ?? TerminalPalette.brightMagenta,
    brightCyan: ansi?[14] ?? TerminalPalette.brightCyan,
    brightWhite: ansi?[15] ?? TerminalPalette.brightWhite,
    searchHitBackground: t.primary.withValues(alpha: 0.3),
    searchHitBackgroundCurrent: t.primary.withValues(alpha: 0.5),
    searchHitForeground: foreground,
  );
}
