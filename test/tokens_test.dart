import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:winssh/ui/theme.dart';
import 'package:winssh/ui/tokens.dart';

/// 设计 token 精确值回归（design-v1.md §7.2 / §7.4）：
/// 颜色只允许出现在 token，此处钉死 hex，防止实现漂移。
void main() {
  test('light tokens match design §7.2', () {
    const t = AppTokens.light;
    expect(t.background, const Color(0xFFF8FAFC));
    expect(t.foreground, const Color(0xFF0F172A));
    expect(t.card, const Color(0xFFFFFFFF));
    expect(t.popover, const Color(0xFFFFFFFF));
    expect(t.primary, const Color(0xFF3B82F6));
    expect(t.primaryForeground, const Color(0xFFFFFFFF));
    expect(t.secondary, const Color(0xFFF1F5F9));
    expect(t.muted, const Color(0xFFF1F5F9));
    expect(t.mutedForeground, const Color(0xFF64748B));
    expect(t.accent, const Color(0xFFEFF6FF));
    expect(t.destructive, const Color(0xFFDC2626));
    expect(t.border, const Color(0xFFE2E8F0));
    expect(t.input, const Color(0xFFE2E8F0));
    expect(t.ring, const Color(0xFF3B82F6));
    expect(t.success, const Color(0xFF16A34A));
    expect(t.warning, const Color(0xFFD97706));
  });

  test('dark tokens match design §7.2', () {
    const t = AppTokens.dark;
    expect(t.background, const Color(0xFF0A1122));
    expect(t.foreground, const Color(0xFFF1F5F9));
    expect(t.card, const Color(0xFF101A30));
    expect(t.popover, const Color(0xFF16223C));
    expect(t.primary, const Color(0xFF38BDF8));
    expect(t.primaryForeground, const Color(0xFF082F49));
    expect(t.secondary, const Color(0xFF1B2740));
    expect(t.muted, const Color(0xFF1B2740));
    expect(t.mutedForeground, const Color(0xFF94A3B8));
    expect(t.accent, const Color(0xFF1E2A4A));
    expect(t.destructive, const Color(0xFFF87171));
    expect(t.destructiveForeground, const Color(0xFF450A0A));
    expect(t.border, const Color(0x1AFFFFFF));
    expect(t.input, const Color(0x26FFFFFF));
    expect(t.ring, const Color(0xFF38BDF8));
    expect(t.success, const Color(0xFF4ADE80));
    expect(t.warning, const Color(0xFFFBBF24));
  });

  test('terminal surface is always dark in both appearances (§7.4)', () {
    expect(AppTokens.light.terminalBg, AppTokens.dark.terminalBg);
    expect(AppTokens.light.terminalFg, AppTokens.dark.terminalFg);
    expect(AppTokens.light.terminalBg, const Color(0xFF050B18));
    expect(AppTokens.light.terminalFg, const Color(0xFFD6D9E0));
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

  test('brand gradient is the logo neon sweep', () {
    expect(AppTokens.brandGradient, const [
      Color(0xFF38BDF8),
      Color(0xFF3B82F6),
      Color(0xFF8B5CF6),
    ]);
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

  test('both themes embed Inter with Noto Sans SC fallback (§7.0)', () {
    for (final b in Brightness.values) {
      final theme = buildAppTheme(b);
      expect(theme.textTheme.bodyMedium?.fontFamily, 'Inter');
      expect(
        theme.textTheme.bodyMedium?.fontFamilyFallback,
        contains('Noto Sans SC'),
      );
      expect(theme.extension<AppTokens>(), isNotNull);
    }
  });

  test('AppTokens lerp endpoints are identity', () {
    expect(
      AppTokens.light.lerp(AppTokens.dark, 0).background,
      AppTokens.light.background,
    );
    expect(
      AppTokens.light.lerp(AppTokens.dark, 1).background,
      AppTokens.dark.background,
    );
  });
}
