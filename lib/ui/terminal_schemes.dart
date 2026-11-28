/// 终端配色方案表：移植自桌面端 `winssh-pro/crates/winssh-terminal/src/scheme.rs`
/// （数据源 alacritty/alacritty-theme，Apache-2.0，见 third_party/alacritty_themes/）。
///
/// 落库存的是方案 id 那一个词，不是整张色表 —— 色表在代码里，跟着版本走
/// （桌面端同语义，§6.2）。全局键 `terminal.scheme`（settings 表），
/// 主机覆盖键 `hosts.terminal_scheme` 列；空串 = 未挑（全局空串走默认档，
/// 主机空串跟全局）。
///
/// **默认档的平台适配**：桌面端空串 = 跟随界面主题（VS Code Dark+/Light+ 随外观切）；
/// 移动端保留「终端面默认恒深」决策（design §7.4），空串恒为 VS Code Dark+
/// （ui/theme.dart 的 TerminalPalette）。具体方案 id 两端同表同义：挑了 Dracula 就恒是 Dracula，
/// 浅色方案（如 GitHub Light）在移动端同样生效，终端面随之变浅。
library;

import 'package:flutter/painting.dart';

part 'terminal_schemes.g.dart';

/// 一套配色：ANSI 16 色 + 前景、底色与光标（与桌面端 Scheme 同构）。
class TerminalScheme {
  const TerminalScheme({
    required this.id,
    required this.name,
    required this.background,
    required this.foreground,
    this.caret,
    required this.ansi16,
  });

  /// 落库存的就是这个词。
  final String id;

  /// 界面上的名字。是专有名词，不进 i18n。
  final String name;

  final Color background;
  final Color foreground;

  /// 光标块的底色。null 表示用前景色 —— 绝大多数方案就是这样。
  final Color? caret;

  /// 标准 8 色接高亮 8 色，索引与 ANSI 编号一致。
  final List<Color> ansi16;

  /// 光标块的底色。
  Color get cursor => caret ?? foreground;

  /// 底色亮度过没过半（与桌面端 scheme::is_light 同一条公式，分组两头一致）。
  bool get isLight {
    final r = (background.toARGB32() >> 16) & 0xff;
    final g = (background.toARGB32() >> 8) & 0xff;
    final b = background.toARGB32() & 0xff;
    return (r * 0.299 + g * 0.587 + b * 0.114) / 255 > 0.5;
  }
}

/// 全部内置方案的查表入口。
abstract final class TerminalSchemes {
  /// 深色在前、浅色在后，组内按名字排；选择器照这个顺序摆、按 [TerminalScheme.isLight] 分组。
  static const List<TerminalScheme> all = _imported;

  /// 旧 id → 上游 id（桌面端 ALIASES 同表）：落库的老选择不作废。
  static const Map<String, String> _aliases = {'one_dark_pro': 'one_dark'};

  /// 按 id 找一套配色。空串（默认/跟随）与认不出的 id 都是 null。
  static TerminalScheme? find(String id) {
    final canonical = _aliases[id] ?? id;
    if (canonical.isEmpty) return null;
    for (final scheme in all) {
      if (scheme.id == canonical) return scheme;
    }
    return null;
  }

  /// 从 settings 表那一行读回来：认不出的当未挑（空串），与桌面端 decode 同语义。
  static String decode(String raw) => find(raw.trim())?.id ?? '';
}
