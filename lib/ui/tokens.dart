import 'package:flutter/material.dart';

import 'style.dart';

/// 设计 token 单源（visual-v2.html / design §7.2）：两视觉体系超集。
///
/// - 体系 A「现代极简」（[classicDark] Obsidian Craft / [classicLight] Ceramic Daylight，默认）：
///   承袭桌面端 WinSSH Pro 中性黑曜石层次与 palette.rs 语义色。
/// - 体系 B「液态玻璃」（[light] / [dark]，可选）：iOS 系统默认色 + liquid_glass_widgets 折射托盘。
///
/// 颜色集中在本文件与 [AppSpacing]/[AppRadius]，页面一律引用 token，不写字面值。
/// 深浅两套完整定义，默认跟随系统；终端面默认恒深（§7.4）。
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
    required this.teal,
    required this.magenta,
    required this.coral,
    required this.sky,
    required this.terminalBg,
    required this.terminalFg,
    required this.terminalChrome,
    required this.keycapBg,
    required this.keycapBorder,
    required this.previewBg,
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

  /// V2 桌面端同源语义色（winssh-pro palette.rs）：
  /// teal = 已连接/配置；magenta = 活跃 SSH 会话脉动；coral = 分组/目录；sky = 链接/辅助。
  final Color teal;
  final Color magenta;
  final Color coral;
  final Color sky;

  /// 终端面默认恒深（§7.4），两种外观同值。
  final Color terminalBg;
  final Color terminalFg;

  /// V2 触感扩展键栏与会话尾输出预览专用暗面（不随界面浅色翻白）。
  final Color terminalChrome;
  final Color keycapBg;
  final Color keycapBorder;
  final Color previewBg;

  /// container / surface 层级 token（§7.2 超集）。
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
      VisualStyle.miuix => isLight ? miuixLight : miuixDark,
    };
  }

  // ---- 体系 C「HyperOS」：flutter_miuix lightColorScheme / darkColorScheme 映射 ----
  // 页面底 = miuix surface（浅 #F7F7F7 / 深 #000000），卡面 = surfaceContainer，
  // 主色 = 小米蓝（#3482FF / #277AF7），分隔 = dividerLine。无卡描边/投影（见 [isMiuix]）。
  static const AppTokens miuixLight = AppTokens(
    background: Color(0xFFF7F7F7),
    foreground: Color(0xFF000000),
    card: Color(0xFFFFFFFF),
    popover: Color(0xFFFFFFFF),
    primary: Color(0xFF3482FF),
    primaryForeground: Color(0xFFFFFFFF),
    secondary: Color(0xFFF0F0F0),
    muted: Color(0xFFF0F0F0),
    mutedForeground: Color(0x99000000),
    accent: Color(0x1A3482FF),
    destructive: Color(0xFFE94634),
    destructiveForeground: Color(0xFFFFFFFF),
    border: Color(0xFFE0E0E0),
    input: Color(0xFFD9D9D9),
    ring: Color(0xFF3482FF),
    success: Color(0xFF1FB863),
    warning: Color(0xFFFF8A00),
    teal: Color(0xFF0FA68A),
    magenta: Color(0xFFE5407F),
    coral: Color(0xFFE07A4F),
    sky: Color(0xFF1A9BF0),
    terminalBg: Color(0xFF000000),
    terminalFg: Color(0xFFE5E5E5),
    terminalChrome: Color(0xFF141414),
    keycapBg: Color(0xFF262626),
    keycapBorder: Color(0x17FFFFFF),
    previewBg: Color(0xFF0D0D0D),
    primaryContainer: Color(0xFFEAF2FF),
    onPrimaryContainer: Color(0xFF3482FF),
    secondaryContainer: Color(0xFFF0F0F0),
    onSecondaryContainer: Color(0xFF303030),
    surfaceContainerLow: Color(0xFFFFFFFF),
    surfaceContainer: Color(0xFFF7F7F7),
    surfaceContainerHigh: Color(0xFFFFFFFF),
    surfaceContainerHighest: Color(0xFFE8E8E8),
    successContainer: Color(0xFFE6F7EE),
    onSuccessContainer: Color(0xFF138A48),
    warningContainer: Color(0xFFFFF3E0),
    onWarningContainer: Color(0xFFB35F00),
    destructiveContainer: Color(0xFFFDF0EE),
    onDestructiveContainer: Color(0xFFE94634),
    inverseSurface: Color(0xFF242424),
    inverseOnSurface: Color(0xFFFFFFFF),
  );

  static const AppTokens miuixDark = AppTokens(
    background: Color(0xFF000000),
    foreground: Color(0xFFF2F2F2),
    card: Color(0xFF242424),
    popover: Color(0xFF2D2D2D),
    primary: Color(0xFF277AF7),
    primaryForeground: Color(0xFFFFFFFF),
    secondary: Color(0xFF434343),
    muted: Color(0xFF2D2D2D),
    mutedForeground: Color(0x80FFFFFF),
    accent: Color(0x26277AF7),
    destructive: Color(0xFFF12522),
    destructiveForeground: Color(0xFFFFFFFF),
    border: Color(0xFF393939),
    input: Color(0xFF404040),
    ring: Color(0xFF277AF7),
    success: Color(0xFF2FCC6B),
    warning: Color(0xFFFF9A1F),
    teal: Color(0xFF3CC9A8),
    magenta: Color(0xFFF0559A),
    coral: Color(0xFFE8916C),
    sky: Color(0xFF4DB3FF),
    terminalBg: Color(0xFF000000),
    terminalFg: Color(0xFFE5E5E5),
    terminalChrome: Color(0xFF141414),
    keycapBg: Color(0xFF262626),
    keycapBorder: Color(0x17FFFFFF),
    previewBg: Color(0xFF0D0D0D),
    primaryContainer: Color(0xFF2B3B54),
    onPrimaryContainer: Color(0xFF4788FF),
    secondaryContainer: Color(0xFF434343),
    onSecondaryContainer: Color(0xFFD9D9D9),
    surfaceContainerLow: Color(0xFF1A1A1A),
    surfaceContainer: Color(0xFF242424),
    surfaceContainerHigh: Color(0xFF2D2D2D),
    surfaceContainerHighest: Color(0xFF3A3A3A),
    successContainer: Color(0x332FCC6B),
    onSuccessContainer: Color(0xFF2FCC6B),
    warningContainer: Color(0x33FF9A1F),
    onWarningContainer: Color(0xFFFF9A1F),
    destructiveContainer: Color(0x33F12522),
    onDestructiveContainer: Color(0xFFFF6B5E),
    inverseSurface: Color(0xFFF2F2F2),
    inverseOnSurface: Color(0xFF000000),
  );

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
    teal: Color(0xFF0F9D7E),
    magenta: Color(0xFFD6247C),
    coral: Color(0xFFC26B4E),
    sky: Color(0xFF0284C7),
    terminalBg: Color(0xFF000000),
    terminalFg: Color(0xFFE5E5E5),
    terminalChrome: Color(0xFF13141A),
    keycapBg: Color(0xFF23242E),
    keycapBorder: Color(0x17FFFFFF),
    previewBg: Color(0xFF0B0C10),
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
    teal: Color(0xFF43C1A0),
    magenta: Color(0xFFE42B87),
    coral: Color(0xFFD9886A),
    sky: Color(0xFF38BDF8),
    terminalBg: Color(0xFF000000),
    terminalFg: Color(0xFFE5E5E5),
    terminalChrome: Color(0xFF13141A),
    keycapBg: Color(0xFF23242E),
    keycapBorder: Color(0x17FFFFFF),
    previewBg: Color(0xFF0B0C10),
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

  // ---- 体系 A「现代极简」（默认 · V2 Ceramic Daylight / Obsidian Craft） ----
  static const AppTokens classicLight = AppTokens(
    background: Color(0xFFF3F4F8), // ceramic canvas
    foreground: Color(0xFF0F172A), // deep slate ink
    card: Color(0xFFFFFFFF),
    popover: Color(0xFFFFFFFF),
    primary: Color(0xFF1D5FD6), // electric cobalt (light)
    primaryForeground: Color(0xFFFFFFFF),
    secondary: Color(0xFFEAECEF),
    muted: Color(0xFFEAECEF),
    mutedForeground: Color(0xFF64748B),
    accent: Color(0x1A1D5FD6),
    destructive: Color(0xFFDC2626),
    destructiveForeground: Color(0xFFFFFFFF),
    border: Color(0xFFE2E5EC),
    input: Color(0xFFCBD2DF),
    ring: Color(0xFF1D5FD6),
    success: Color(0xFF0F9D7E),
    warning: Color(0xFFD97706),
    teal: Color(0xFF0F9D7E),
    magenta: Color(0xFFD6247C),
    coral: Color(0xFFC26B4E),
    sky: Color(0xFF0284C7),
    terminalBg: Color(0xFF000000),
    terminalFg: Color(0xFFE5E5E5),
    terminalChrome: Color(0xFF13141A),
    keycapBg: Color(0xFF23242E),
    keycapBorder: Color(0x17FFFFFF),
    previewBg: Color(0xFF0B0C10),
    primaryContainer: Color(0xFFE5EEFC),
    onPrimaryContainer: Color(0xFF1D5FD6),
    secondaryContainer: Color(0xFFE8ECF5),
    onSecondaryContainer: Color(0xFF1E293B),
    surfaceContainerLow: Color(0xFFF8F9FC),
    surfaceContainer: Color(0xFFF1F3F7),
    surfaceContainerHigh: Color(0xFFFFFFFF),
    surfaceContainerHighest: Color(0xFFE8EEFA),
    successContainer: Color(0xFFDCFCE7),
    onSuccessContainer: Color(0xFF0F766E),
    warningContainer: Color(0xFFFEF3C7),
    onWarningContainer: Color(0xFF92400E),
    destructiveContainer: Color(0xFFFEE2E2),
    onDestructiveContainer: Color(0xFFB91C1C),
    inverseSurface: Color(0xFF18181F),
    inverseOnSurface: Color(0xFFF4F4F6),
  );

  static const AppTokens classicDark = AppTokens(
    background: Color(0xFF09090C), // obsidian canvas
    foreground: Color(0xFFF4F4F6),
    card: Color(0xFF121217), // surface card
    popover: Color(0xFF1B1B23),
    primary: Color(0xFF3B82F6), // electric cobalt (dark)
    primaryForeground: Color(0xFFFFFFFF),
    secondary: Color(0xFF1A1A22),
    muted: Color(0xFF15151C),
    mutedForeground: Color(0xFF848494),
    accent: Color(0x263B82F6),
    destructive: Color(0xFFEF4444),
    destructiveForeground: Color(0xFFFFFFFF),
    border: Color(0xFF23232D),
    input: Color(0xFF2E2E3A),
    ring: Color(0xFF3B82F6),
    success: Color(0xFF43C1A0), // WinSSH desktop teal
    warning: Color(0xFFF59E0B),
    teal: Color(0xFF43C1A0),
    magenta: Color(0xFFE42B87), // WinSSH desktop live-session dot
    coral: Color(0xFFD9886A), // WinSSH desktop host group folder
    sky: Color(0xFF38BDF8),
    terminalBg: Color(0xFF000000),
    terminalFg: Color(0xFFE5E5E5),
    terminalChrome: Color(0xFF13141A),
    keycapBg: Color(0xFF23242E),
    keycapBorder: Color(0x17FFFFFF),
    previewBg: Color(0xFF0B0C10),
    primaryContainer: Color(0x263B82F6),
    onPrimaryContainer: Color(0xFF60A5FA),
    secondaryContainer: Color(0xFF1F2029),
    onSecondaryContainer: Color(0xFFF4F4F6),
    surfaceContainerLow: Color(0xFF0E0E13),
    surfaceContainer: Color(0xFF121217),
    surfaceContainerHigh: Color(0xFF18181F),
    surfaceContainerHighest: Color(0xFF252530),
    successContainer: Color(0x2443C1A0),
    onSuccessContainer: Color(0xFF43C1A0),
    warningContainer: Color(0x24F59E0B),
    onWarningContainer: Color(0xFFF59E0B),
    destructiveContainer: Color(0x26EF4444),
    onDestructiveContainer: Color(0xFFF87171),
    inverseSurface: Color(0xFFF4F4F6),
    inverseOnSurface: Color(0xFF121217),
  );

  static AppTokens of(BuildContext context) =>
      Theme.of(context).extension<AppTokens>() ?? AppTokens.light;

  /// V2 衍生语义辅助色（不改动既有静态 token 契约）。
  bool get isDark => background.computeLuminance() < 0.5;

  /// 是否处于液态玻璃体系（区分 iOS 系统色表与经典黑曜/陶瓷色表）。
  bool get isGlass =>
      primary == const Color(0xFF007AFF) ||
      primary == const Color(0xFF0A84FF);

  /// 是否处于 HyperOS（miuix）体系（小米蓝主色哨兵，同 [isGlass] 判定方式）。
  bool get isMiuix =>
      primary == const Color(0xFF3482FF) ||
      primary == const Color(0xFF277AF7);

  /// V2 卡片外描边：经典用精确 border；玻璃体系用轻盈细线替代 60% 灰系统分隔线；
  /// HyperOS 卡片无描边（靠卡面与页面底色反差建立层次）。
  Color get cardBorder => isMiuix
      ? const Color(0x00000000)
      : isGlass
      ? (isDark ? const Color(0x1CFFFFFF) : const Color(0x14000000))
      : border;

  /// V2 内凹次表面（指纹框 / 密钥摘要卡 / 面包屑槽 / 平板侧栏底）：
  /// 保证玻璃暗色（card 与 muted 同色）下仍有清晰层级反差。
  Color get recessed => isMiuix
      ? (isDark ? const Color(0xFF1A1A1A) : const Color(0xFFF0F0F0))
      : isGlass
      ? (isDark ? const Color(0xFF121215) : const Color(0xFFF2F2F7))
      : (isDark ? const Color(0xFF0C0C10) : const Color(0xFFEEF0F5));

  /// V2 主按钮轻光晕投影（经典深/浅主操作按钮，visual-v2 .btn-primary）。
  List<BoxShadow> get primaryButtonShadow => [
    BoxShadow(
      color: primarySolid.withValues(alpha: isDark ? 0.55 : 0.35),
      blurRadius: 16,
      spreadRadius: -6,
      offset: const Offset(0, 6),
    ),
  ];

  /// V2 主实心按钮色（深色 #2563EB、浅色 #1D5FD6，玻璃体系沿用 primary）。
  Color get primarySolid =>
      primary == const Color(0xFF3B82F6) ? const Color(0xFF2563EB) : primary;

  /// V2 卡片内部分隔微细线：HyperOS 直接取 MiuixColors.dividerLine；
  /// 其余体系深色 5% 白 / 浅色 6% 深墨。
  Color get dividerHairline => isMiuix
      ? border
      : (isDark ? const Color(0x0DFFFFFF) : const Color(0x0F0F172A));

  /// V2 浅色陶瓷卡轻微层次投影（深色无投影，靠 1px 描边建立层次）。
  List<BoxShadow>? get cardShadow => (isDark || isMiuix)
      ? null
      : const [
          BoxShadow(
            color: Color(0x0A0F172A),
            blurRadius: 3,
            offset: Offset(0, 1),
          ),
        ];

  Color get primaryRing => primary.withValues(alpha: isDark ? 0.34 : 0.28);

  /// V2 上下文菜单 / 弹层面：HyperOS 取 MiuixColors.background（浅纯白 / 深 #242424）；
  /// 其余体系深色黑曜浮层 / 浅色陶瓷白。
  Color get menuSurface => isMiuix
      ? card
      : (isDark ? muted : surfaceContainerHigh);

  /// V2 弹层外描边（--border-strong），比卡片描边重一档。
  Color get borderStrong =>
      isDark ? const Color(0x21FFFFFF) : const Color(0x240F172A);

  /// V2 菜单项按压 / 悬停井底（--well）。
  Color get well =>
      isDark ? const Color(0x0CFFFFFF) : const Color(0x0C0F172A);

  /// V2 长按抬升 scrim：HyperOS 取 MiuixColors.windowDimming（浅 30% / 深 60%）。
  Color get scrim => isMiuix
      ? (isDark ? const Color(0x99000000) : const Color(0x4D000000))
      : (isDark ? const Color(0x9E000000) : const Color(0x5C0F172A));

  /// V2 菜单浮层投影（.ctx-menu box-shadow）。
  List<BoxShadow> get menuShadow => const [
    BoxShadow(
      color: Color(0xB8000000),
      blurRadius: 56,
      spreadRadius: -10,
      offset: Offset(0, 24),
    ),
  ];

  /// V2 长按目标卡片原地抬升投影（.card-group highlight box-shadow）。
  List<BoxShadow> get liftShadow => [
    BoxShadow(
      color: isDark ? const Color(0x99000000) : const Color(0x40000000),
      blurRadius: 48,
      offset: const Offset(0, 22),
    ),
  ];

  /// V2 浮层顶部 1px 内高光（--top-glow inset）。
  Color get topGlow => isMiuix
      ? const Color(0x00000000)
      : (isDark ? const Color(0x0BFFFFFF) : const Color(0xE6FFFFFF));
  Color get tealSoft => teal.withValues(alpha: isDark ? 0.14 : 0.12);
  Color get tealRing => teal.withValues(alpha: isDark ? 0.38 : 0.32);
  Color get coralSoft => coral.withValues(alpha: isDark ? 0.16 : 0.14);
  Color get skySoft => sky.withValues(alpha: isDark ? 0.15 : 0.13);
  Color get magentaSoft => magenta.withValues(alpha: isDark ? 0.16 : 0.13);
  Color get warningSoft => warning.withValues(alpha: isDark ? 0.16 : 0.14);
  Color get warningRing => warning.withValues(alpha: isDark ? 0.38 : 0.30);

  /// V3 主机机架分组卡圆角：液态玻璃 22pt 同心超椭圆 / 经典 16pt 精密卡片。
  double get hostCardRadius => isGlass ? 22.0 : AppRadius.lg;

  /// V3 一体化机架分组顶栏底色：比正文卡面微抬/微暖一档，界定模块边界。
  Color get cardHeader => isMiuix
      ? (isDark ? const Color(0xFF2A2A2A) : const Color(0xFFFAFAFA))
      : isGlass
      ? (isDark ? const Color(0xFF232327) : const Color(0xFFFAFAFC))
      : (isDark ? const Color(0xFF16161F) : const Color(0xFFF8F9FC));

  /// V3 活跃会话微卡内嵌终端尾输出槽底色。
  Color get termMiniBg => isMiuix
      ? (isDark ? const Color(0xFF141414) : const Color(0xFFF2F2F2))
      : isGlass
      ? (isDark ? const Color(0xFF121215) : const Color(0xFFF2F2F7))
      : (isDark ? const Color(0xFF0A0B0E) : const Color(0xFFF1F4F9));

  /// V3 低存在感元信息前景色（相对时间 / 密码图标 / 折叠箭头）。
  Color get faintForeground => (isGlass || isMiuix)
      ? mutedForeground.withValues(alpha: 0.72)
      : (isDark ? const Color(0xFF555767) : const Color(0xFF94A3B8));

  /// V3 克制 OS 平台徽标配色（深/浅双档独立校准，全部集中于 token 单源）。
  ({Color fg, Color bg}) osStyle(String platform) {
    final p = platform.trim().toLowerCase();
    final Color fg;
    if (p.contains('ubuntu')) {
      fg = isDark ? const Color(0xFFF97316) : const Color(0xFFEA580C);
    } else if (p.contains('debian') || p.contains('redhat') || p.contains('rhel')) {
      fg = isDark ? const Color(0xFFFB7185) : const Color(0xFFE11D48);
    } else if (p.contains('alpine')) {
      fg = isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);
    } else if (p.contains('rocky')) {
      fg = isDark ? const Color(0xFF34D399) : const Color(0xFF059669);
    } else if (p.contains('arch')) {
      fg = isDark ? const Color(0xFF22D3EE) : const Color(0xFF0891B2);
    } else if (p.contains('win') || p.contains('centos')) {
      fg = isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);
    } else {
      fg = primary;
    }
    return (fg: fg, bg: fg.withValues(alpha: isDark ? 0.14 : 0.10));
  }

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
    Color? teal,
    Color? magenta,
    Color? coral,
    Color? sky,
    Color? terminalBg,
    Color? terminalFg,
    Color? terminalChrome,
    Color? keycapBg,
    Color? keycapBorder,
    Color? previewBg,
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
      teal: teal ?? this.teal,
      magenta: magenta ?? this.magenta,
      coral: coral ?? this.coral,
      sky: sky ?? this.sky,
      terminalBg: terminalBg ?? this.terminalBg,
      terminalFg: terminalFg ?? this.terminalFg,
      terminalChrome: terminalChrome ?? this.terminalChrome,
      keycapBg: keycapBg ?? this.keycapBg,
      keycapBorder: keycapBorder ?? this.keycapBorder,
      previewBg: previewBg ?? this.previewBg,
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
      teal: Color.lerp(teal, other.teal, t)!,
      magenta: Color.lerp(magenta, other.magenta, t)!,
      coral: Color.lerp(coral, other.coral, t)!,
      sky: Color.lerp(sky, other.sky, t)!,
      terminalBg: Color.lerp(terminalBg, other.terminalBg, t)!,
      terminalFg: Color.lerp(terminalFg, other.terminalFg, t)!,
      terminalChrome: Color.lerp(terminalChrome, other.terminalChrome, t)!,
      keycapBg: Color.lerp(keycapBg, other.keycapBg, t)!,
      keycapBorder: Color.lerp(keycapBorder, other.keycapBorder, t)!,
      previewBg: Color.lerp(previewBg, other.previewBg, t)!,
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

/// 圆角 token：基准 8（§7.2）；V2 卡片 16、按钮/输入 11–12、弹层 24–28。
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
/// reduceMotion 时全部直切。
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
