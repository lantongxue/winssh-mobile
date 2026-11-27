import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'tokens.dart';

/// 双端同一 ThemeData（§7.0：不做 Material 3 / iOS 双轨）。
/// Material 基件在此统一压平观感，分叉控件由 ui 层自绘。
ThemeData buildAppTheme(Brightness brightness) {
  final t = brightness == Brightness.light ? AppTokens.light : AppTokens.dark;
  final base = ThemeData(
    brightness: brightness,
    useMaterial3: true,
    fontFamily: 'Inter',
    fontFamilyFallback: const ['Noto Sans SC'],
  );

  final textTheme = base.textTheme
      .copyWith(
        displaySmall: base.textTheme.displaySmall?.copyWith(
          fontSize: AppFontSize.largeTitle,
          fontWeight: FontWeight.w700,
          color: t.foreground,
          height: 1.25,
        ),
        titleLarge: base.textTheme.titleLarge?.copyWith(
          fontSize: AppFontSize.largeTitle,
          fontWeight: FontWeight.w700,
          color: t.foreground,
          height: 1.25,
        ),
        titleMedium: base.textTheme.titleMedium?.copyWith(
          fontSize: AppFontSize.title,
          fontWeight: FontWeight.w600,
          color: t.foreground,
          height: 1.3,
        ),
        titleSmall: base.textTheme.titleSmall?.copyWith(
          fontSize: AppFontSize.body,
          fontWeight: FontWeight.w600,
          color: t.foreground,
        ),
        bodyLarge: base.textTheme.bodyLarge?.copyWith(
          fontSize: AppFontSize.body,
          color: t.foreground,
          height: 1.4,
        ),
        bodyMedium: base.textTheme.bodyMedium?.copyWith(
          fontSize: AppFontSize.body,
          color: t.foreground,
          height: 1.4,
        ),
        bodySmall: base.textTheme.bodySmall?.copyWith(
          fontSize: AppFontSize.secondary,
          color: t.mutedForeground,
          height: 1.35,
        ),
        labelLarge: base.textTheme.labelLarge?.copyWith(
          fontSize: AppFontSize.body,
          fontWeight: FontWeight.w600,
          color: t.foreground,
        ),
        labelMedium: base.textTheme.labelMedium?.copyWith(
          fontSize: AppFontSize.secondary,
          fontWeight: FontWeight.w500,
          color: t.foreground,
        ),
        labelSmall: base.textTheme.labelSmall?.copyWith(
          fontSize: AppFontSize.caption,
          color: t.mutedForeground,
          height: 1.3,
        ),
      )
      .apply(fontFamily: 'Inter', fontFamilyFallback: const ['Noto Sans SC']);

  return base.copyWith(
    scaffoldBackgroundColor: t.background,
    colorScheme: base.colorScheme.copyWith(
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
    ),
    textTheme: textTheme,
    dividerTheme: DividerThemeData(color: t.border, thickness: 1, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: t.background,
      foregroundColor: t.foreground,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: textTheme.titleMedium,
      systemOverlayStyle: brightness == Brightness.light
          ? SystemUiOverlayStyle.dark
          : SystemUiOverlayStyle.light,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: t.popover,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: t.popover,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadius.lg),
        ),
      ),
      showDragHandle: false,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: t.popover,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        side: BorderSide(color: t.border),
      ),
      titleTextStyle: textTheme.titleMedium,
      contentTextStyle: textTheme.bodySmall?.copyWith(color: t.foreground),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: t.popover,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: BorderSide(color: t.border),
      ),
      textStyle: textTheme.bodyMedium,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: t.primary,
      linearTrackColor: t.muted,
      circularTrackColor: t.muted,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: t.card,
      hintStyle: textTheme.bodyMedium?.copyWith(color: t.mutedForeground),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.md,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: BorderSide(color: t.input),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: BorderSide(color: t.input),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: BorderSide(color: t.ring, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: BorderSide(color: t.destructive),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: BorderSide(color: t.destructive, width: 1.5),
      ),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: t.primary,
      selectionColor: t.primary.withValues(alpha: 0.25),
      selectionHandleColor: t.primary,
    ),
    extensions: [t],
  );
}

/// 终端 ANSI 16 色固定 VS Code 调色板（§7.4 / CLAUDE.md），深底设计、恒深。
/// 供 xterm TerminalTheme 使用（27 色，含搜索高亮派生）。
abstract final class TerminalPalette {
  static const Color background = Color(0xFF050B18); // terminal-bg token
  static const Color foreground = Color(0xFFD6D9E0); // terminal-fg token
  static const Color cursor = Color(0xFF38BDF8);
  static const Color selection = Color(0x4038BDF8);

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