import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:winssh/ui/theme.dart';
import 'package:winssh/ui/tokens.dart';

/// 设计 token 精确值回归：颜色只允许出现在 token，此处钉死 hex，防止实现漂移。
/// 默认 UI 使用 classic token（
/// systemGroupedBackground / label / separator / systemRed·Green·Orange）。
void main() {
  test('light tokens are the iOS system palette', () {
    const t = AppTokens.classicLight;
    expect(t.background, const Color(0xFFF2F2F7)); // systemGroupedBackground
    expect(t.foreground, const Color(0xFF000000)); // label
    expect(t.card, const Color(0xFFFFFFFF)); // secondarySystemGroupedBackground
    expect(t.popover, const Color(0xFFFFFFFF));
    expect(t.primary, const Color(0xFF007AFF)); // systemBlue
    expect(t.primaryForeground, const Color(0xFFFFFFFF));
    expect(t.secondary, const Color(0xFFE5E5EA)); // systemGray5
    expect(t.muted, const Color(0xFFF2F2F7)); // systemGray6
    expect(t.mutedForeground, const Color(0x993C3C43)); // secondaryLabel
    expect(t.accent, const Color(0x1A007AFF)); // systemBlue 10%
    expect(t.destructive, const Color(0xFFFF3B30)); // systemRed
    expect(t.border, const Color(0x493C3C43)); // separator
    expect(t.input, const Color(0x493C3C43));
    expect(t.ring, const Color(0xFF007AFF));
    expect(t.success, const Color(0xFF34C759)); // systemGreen
    expect(t.warning, const Color(0xFFFF9500)); // systemOrange
  });

  test('dark tokens are the iOS system palette', () {
    const t = AppTokens.classicDark;
    expect(t.background, const Color(0xFF000000)); // systemGroupedBackground
    expect(t.foreground, const Color(0xFFFFFFFF)); // label
    expect(t.card, const Color(0xFF1C1C1E)); // secondarySystemGroupedBackground
    expect(t.popover, const Color(0xFF2C2C2E));
    expect(t.primary, const Color(0xFF0A84FF)); // systemBlue (dark)
    expect(t.primaryForeground, const Color(0xFFFFFFFF));
    expect(t.secondary, const Color(0xFF2C2C2E)); // systemGray5
    expect(t.muted, const Color(0xFF1C1C1E)); // systemGray6
    expect(t.mutedForeground, const Color(0x99EBEBF5)); // secondaryLabel
    expect(t.accent, const Color(0x260A84FF)); // systemBlue 15%
    expect(t.destructive, const Color(0xFFFF453A)); // systemRed (dark)
    expect(t.destructiveForeground, const Color(0xFFFFFFFF));
    expect(t.border, const Color(0x99545458)); // separator
    expect(t.input, const Color(0x99545458));
    expect(t.ring, const Color(0xFF0A84FF));
    expect(t.success, const Color(0xFF30D158)); // systemGreen (dark)
    expect(t.warning, const Color(0xFFFF9F0A)); // systemOrange (dark)
  });

  test('terminal surface is always dark in both appearances (§7.4)', () {
    expect(AppTokens.classicLight.terminalBg, AppTokens.classicDark.terminalBg);
    expect(AppTokens.classicLight.terminalFg, AppTokens.classicDark.terminalFg);
    expect(AppTokens.classicLight.terminalBg, const Color(0xFF000000));
    expect(AppTokens.classicLight.terminalFg, const Color(0xFFE5E5E5));
  });

  test('ANSI 16 colors are the VS Code palette (CLAUDE.md hard rule)', () {
    expect(TerminalPalette.black, const Color(0xFF000000));
    expect(TerminalPalette.red, const Color(0xFFCD3131));
    expect(TerminalPalette.green, const Color(0xFF0DBC79));
    expect(TerminalPalette.yellow, const Color(0xFFE5E510));
    expect(TerminalPalette.blue, const Color(0xFF2472C8));
    expect(TerminalPalette.magenta, const Color(0xFFBC3FBC));
    expect(TerminalPalette.cyan, const Color(0xFF11A8CD));
    expect(TerminalPalette.white, const Color(0xFFE5E5E5));
    expect(TerminalPalette.brightBlack, const Color(0xFF666666));
    expect(TerminalPalette.brightRed, const Color(0xFFF14C4C));
    expect(TerminalPalette.brightGreen, const Color(0xFF23D18B));
    expect(TerminalPalette.brightYellow, const Color(0xFFF5F543));
    expect(TerminalPalette.brightBlue, const Color(0xFF3B8EEA));
    expect(TerminalPalette.brightMagenta, const Color(0xFFD670D6));
    expect(TerminalPalette.brightCyan, const Color(0xFF29B8DB));
    expect(TerminalPalette.brightWhite, const Color(0xFFFFFFFF));
  });

  test('scale tokens: spacing / radius / font size / breakpoint', () {
    expect(
      [
        AppSpacing.xs,
        AppSpacing.sm,
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.xl,
        AppSpacing.xxl,
      ],
      [4, 8, 12, 16, 24, 32],
    );
    expect(AppRadius.md, 8);
    expect(
      [
        AppFontSize.caption,
        AppFontSize.secondary,
        AppFontSize.body,
        AppFontSize.title,
        AppFontSize.largeTitle,
      ],
      [11, 13, 15, 17, 22],
    );
    expect(AppBreakpoints.regular, 600);
  });

  test('both themes inherit the platform system font (no embedded Inter/Noto)', () {
    for (final b in Brightness.values) {
      final theme = buildAppTheme(b);
      final platformDefault = ThemeData(brightness: b, useMaterial3: true);
      // 不注入内嵌品牌字体：正文 fontFamily 与平台默认一致
      // （iOS/macOS = SF Pro，Android = Roboto，即系统字体；用户已接受平台回退）。
      expect(
        theme.textTheme.bodyMedium?.fontFamily,
        platformDefault.textTheme.bodyMedium?.fontFamily,
      );
      expect(theme.textTheme.bodyMedium?.fontFamily, isNot('Inter'));
      expect(theme.extension<AppTokens>(), isNotNull);
    }
  });

  test('AppTokens lerp endpoints are identity', () {
    expect(
      AppTokens.classicLight.lerp(AppTokens.classicDark, 0).background,
      AppTokens.classicLight.background,
    );
    expect(
      AppTokens.classicLight.lerp(AppTokens.classicDark, 1).background,
      AppTokens.classicDark.background,
    );
  });
}