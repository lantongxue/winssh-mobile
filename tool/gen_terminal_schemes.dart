/// 把 `third_party/alacritty_themes/` 的 alacritty 主题 TOML 转成静态 Dart 表
/// `lib/ui/terminal_schemes.g.dart`（`terminal_schemes.dart` 的 part）。
///
/// 转换规则与桌面端 `winssh-pro/crates/winssh-terminal/build.rs` 逐条一致，
/// 保证两端同一份方案表（同一 id、同一色值、同一排序）：
/// - 标准/高亮 8 色缺档回 alacritty 0.12 默认（不是回同位标准色）；
/// - 高亮黑与底色相同的整题剔除（`\x1b[90m` 整段隐形）；
/// - 选中洗色与底色分不开的整题剔除（WCAG 对比度 < 1.5，选区隐形）；
/// - 界面名取文件头 `# Colors (Name)` 注释，没有就按文件名拼；
/// - 深色在前、浅色在后，组内按名字（小写）排，再按 id。
///
/// 运行：`dart run tool/gen_terminal_schemes.dart`（无第三方依赖；
/// 只解析 colors.primary/normal/bright/cursor 四节的 `key = '#RRGGBB'`，
/// 其余节——search/hints 的行内表等——原样跳过）。
library;

import 'dart:io';
import 'dart:math' as math;

const _ansiNames = [
  'black',
  'red',
  'green',
  'yellow',
  'blue',
  'magenta',
  'cyan',
  'white',
];

/// alacritty 0.12 默认 16 色（与 build.rs 的 DEFAULT_NORMAL/DEFAULT_BRIGHT 同值）。
const _defaultNormal = [
  0x1d1f21,
  0xcc6666,
  0xb5bd68,
  0xf0c674,
  0x81a2be,
  0xb294bb,
  0x8abeb7,
  0xc5c8c6,
];
const _defaultBright = [
  0x767676,
  0xd54e53,
  0xb9ca77,
  0xe7c547,
  0x7aa6da,
  0xc397d8,
  0x70c0ba,
  0xffffff,
];

/// 选区洗色两档与兑入量（桌面端 SELECTION_LIFT / SELECTION_SHADE 同数）：
/// 收表时用来剔除"选区在这套底色上隐形"的主题。
const _washLift = (0x3b82f6, 0.5);
const _washShade = (0x1d4ed8, 0.42);

class _Entry {
  _Entry({
    required this.id,
    required this.name,
    required this.background,
    required this.foreground,
    required this.caret,
    required this.ansi16,
    required this.light,
  });

  final String id;
  final String name;
  final int background;
  final int foreground;
  final int? caret;
  final List<int> ansi16;
  final bool light;
}

void main() {
  final dir = Directory('third_party/alacritty_themes');
  final paths =
      dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.toml'))
          .map((f) => f.path)
          .toList()
        ..sort();
  if (paths.isEmpty) {
    stderr.writeln('third_party/alacritty_themes/ 里没有 TOML');
    exit(1);
  }

  final entries = <_Entry>[];
  for (final path in paths) {
    final raw = File(path).readAsStringSync();
    final stem = path.split(Platform.pathSeparator).last.split('/').last;
    final id = stem.substring(0, stem.length - '.toml'.length);
    try {
      entries.add(_parseTheme(raw, id));
    } on String catch (reason) {
      stdout.writeln('主题 $id 跳过：$reason');
    }
  }
  if (entries.isEmpty) {
    stderr.writeln('一套能用的主题都没有');
    exit(1);
  }

  entries.sort((a, b) {
    final byLight = (a.light ? 1 : 0).compareTo(b.light ? 1 : 0);
    if (byLight != 0) return byLight;
    final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return byName != 0 ? byName : a.id.compareTo(b.id);
  });

  File('lib/ui/terminal_schemes.g.dart').writeAsStringSync(_render(entries));
  stdout.writeln('生成 ${entries.length} 套方案 → lib/ui/terminal_schemes.g.dart');
}

/// 一套主题 TOML → 一条 [_Entry]。解析或校验不过抛 [String]，整题跳过。
_Entry _parseTheme(String raw, String id) {
  final sections = _parseSections(raw);
  final primary = sections['colors.primary'];
  final normal = sections['colors.normal'];
  if (primary == null) throw '缺 [colors.primary]';
  if (normal == null) throw '缺 [colors.normal]';

  final background = _hex(primary['background'], '底色');
  final foreground = _hex(primary['foreground'], '前景');

  final ansi16 = List<int>.filled(16, 0);
  for (var i = 0; i < 8; i++) {
    final value = normal[_ansiNames[i]];
    ansi16[i] = value == null
        ? _defaultNormal[i]
        : _hex(value, '标准 ${_ansiNames[i]}');
  }
  final bright = sections['colors.bright'];
  for (var i = 0; i < 8; i++) {
    final value = bright?[_ansiNames[i]];
    ansi16[8 + i] = value == null
        ? _defaultBright[i]
        : _hex(value, '高亮 ${_ansiNames[i]}');
  }

  if (ansi16[8] == background) {
    throw '高亮黑与底色相同，\\x1b[90m 会整段隐形';
  }
  if (_washContrast(background) < 1.5) {
    throw '选中洗色与底色分不开，选区在这套主题上隐形';
  }

  // 光标色解析失败不剔题（build.rs 同语义：caret 落空用前景）。
  int? caret;
  final cursorValue = sections['colors.cursor']?['cursor'];
  if (cursorValue != null) {
    try {
      caret = _hex(cursorValue, '光标');
    } on String {
      caret = null;
    }
  }

  return _Entry(
    id: id,
    name: _displayName(raw, id),
    background: background,
    foreground: foreground,
    caret: caret,
    ansi16: ansi16,
    light: _isLight(background),
  );
}

/// 只收 colors.primary/normal/bright/cursor 四节的 `key = '值'`；
/// 其余节（dim/search/hints…，含行内表）整节跳过。要紧节里出现
/// 非引号值一律按解析失败处理（alacritty 色值只有 '#RRGGBB' 一种写法）。
Map<String, Map<String, String>> _parseSections(String raw) {
  const cared = {
    'colors.primary',
    'colors.normal',
    'colors.bright',
    'colors.cursor',
  };
  final result = <String, Map<String, String>>{};
  var section = '';
  for (final rawLine in raw.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    if (line.startsWith('[')) {
      final end = line.indexOf(']');
      if (end < 0) throw '坏节头：$line';
      section = line.substring(1, end).trim();
      continue;
    }
    if (!cared.contains(section)) continue;
    final eq = line.indexOf('=');
    if (eq < 0) throw '$section 里坏行：$line';
    final key = line.substring(0, eq).trim();
    final value = line.substring(eq + 1).trim();
    if (!value.startsWith("'") && !value.startsWith('"')) {
      throw '$section.$key 不是引号色值：$line';
    }
    final quote = value[0];
    final close = value.indexOf(quote, 1);
    if (close < 0) throw '$section.$key 引号不闭合：$line';
    (result[section] ??= {})[key] = value.substring(1, close);
  }
  return result;
}

/// `'#RRGGBB'` → `0xRRGGBB`。别的写法（CellForeground 之类）一律失败。
int _hex(String? value, String what) {
  final v = value?.trim() ?? '';
  if (!v.startsWith('#') || v.length != 7) {
    throw '$what "$v" 不是 #RRGGBB';
  }
  final color = int.tryParse(v.substring(1), radix: 16);
  if (color == null) throw '$what "$v" 不是 #RRGGBB';
  return color;
}

/// 界面名：文件头 `# Colors (Gruvbox dark)` 注释里有就用它，
/// 没有就按文件名拼（`catppuccin_mocha` → `Catppuccin Mocha`）。
String _displayName(String raw, String id) {
  for (final rawLine in raw.split('\n')) {
    final line = rawLine.trim();
    if (!line.startsWith('#')) continue;
    final open = line.indexOf('(');
    if (open < 0) continue;
    final close = line.indexOf(')', open);
    if (close < 0) continue;
    final before = line
        .substring(0, open)
        .replaceFirst(RegExp(r'^#+'), '')
        .trim();
    if (before.toLowerCase() != 'colors') continue;
    final name = line.substring(open + 1, close).trim();
    if (name.isNotEmpty) return name;
  }
  return id
      .split('_')
      .map((part) {
        if (part.isEmpty) return part;
        final first = part[0];
        final isLower =
            first.codeUnitAt(0) >= 0x61 && first.codeUnitAt(0) <= 0x7a;
        return isLower ? first.toUpperCase() + part.substring(1) : part;
      })
      .join(' ');
}

/// 底色亮度过没过半（与桌面端 scheme::is_light 同公式）。
bool _isLight(int color) {
  final r = (color >> 16) & 0xff;
  final g = (color >> 8) & 0xff;
  final b = color & 0xff;
  return (r * 0.299 + g * 0.587 + b * 0.114) / 255 > 0.5;
}

/// 两档洗色兑进底色后与底色的 WCAG 对比度里较好的那一档（build.rs 同算法）。
double _washContrast(int background) {
  double channel(double value) => value <= 0.03928
      ? value / 12.92
      : math.pow((value + 0.055) / 1.055, 2.4).toDouble();
  double luminance(int color) =>
      0.2126 * channel(((color >> 16) & 0xff) / 255) +
      0.7152 * channel(((color >> 8) & 0xff) / 255) +
      0.0722 * channel((color & 0xff) / 255);
  double contrast(double a, double b) =>
      ((a > b ? a : b) + 0.05) / ((a < b ? a : b) + 0.05);
  int wash((int, double) tint) {
    final (color, share) = tint;
    int mix(int shift) {
      final base = (background >> shift) & 0xff;
      final t = (color >> shift) & 0xff;
      return (t * share + base * (1 - share)).round();
    }

    return mix(16) << 16 | mix(8) << 8 | mix(0);
  }

  final base = luminance(background);
  final a = contrast(base, luminance(wash(_washLift)));
  final b = contrast(base, luminance(wash(_washShade)));
  return a > b ? a : b;
}

String _render(List<_Entry> entries) {
  final out = StringBuffer()
    ..writeln('// GENERATED —— 由 tool/gen_terminal_schemes.dart 从')
    ..writeln('// third_party/alacritty_themes/ 生成，别手改；改主题改那边的 TOML 后重跑生成器。')
    ..writeln('// 主题表来源 alacritty/alacritty-theme（Apache-2.0，许可证随目录带一份），')
    ..writeln('// 经桌面端 winssh-pro/crates/winssh-terminal/themes/ 同步。')
    ..writeln('// 深色在前、浅色在后，组内按名字排（与桌面端 build.rs 同序）。')
    ..writeln()
    ..writeln("part of 'terminal_schemes.dart';")
    ..writeln()
    ..writeln('const List<TerminalScheme> _imported = [');
  for (final e in entries) {
    out
      ..writeln('  TerminalScheme(')
      ..writeln("    id: '${e.id}',")
      ..writeln("    name: '${_dartEscape(e.name)}',")
      ..writeln(
        '    background: Color(0xFF${e.background.toRadixString(16).padLeft(6, '0')}),',
      )
      ..writeln(
        '    foreground: Color(0xFF${e.foreground.toRadixString(16).padLeft(6, '0')}),',
      );
    if (e.caret != null) {
      out.writeln(
        '    caret: Color(0xFF${e.caret!.toRadixString(16).padLeft(6, '0')}),',
      );
    }
    out.writeln('    ansi16: [');
    for (var row = 0; row < 2; row++) {
      final colors = e.ansi16
          .sublist(row * 8, row * 8 + 8)
          .map((c) => 'Color(0xFF${c.toRadixString(16).padLeft(6, '0')})')
          .join(', ');
      out.writeln('      $colors,');
    }
    out
      ..writeln('    ],')
      ..writeln('  ),');
  }
  out.writeln('];');
  return out.toString();
}

String _dartEscape(String s) =>
    s.replaceAll(r'\', r'\\').replaceAll("'", r"\'");
