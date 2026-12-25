import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../ui/field.dart';
import '../../ui/icon.dart';
import '../../ui/icon_tile.dart';
import '../../ui/icons.dart';
import '../../ui/sheet.dart';
import '../../ui/terminal_schemes.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';

/// 终端配色选择器（设置页与终端会话共用，移植桌面端 SchemePicker 的数据与分组）：
/// 可搜索一列方案，「跟随」档独占开头，其余按深色/浅色分组（组内按名字排）。
/// 点选即生效（移动端弹层惯例，同字号滑杆）：弹层不收起，勾随点选移动，
/// 会话里弹层上方露出的终端实时换色；收起（X / 下滑）即完成。
///
/// 性能：列表项用轻量数据模型惰性构建（不预创建 174 份 Widget 树），
/// 16 色点阵走单次 CustomPaint 绘制，首帧打开与 120Hz 滚动均保持亚毫秒构建。
Future<void> showTerminalSchemeSheet(
  BuildContext context, {
  required String selected,
  required String followLabel,
  required ValueChanged<String> onSelected,
}) {
  final t = context.tokens;
  return showAppSheet(
    context,
    title: 'scheme.title'.tr,
    leading: AppIconTile(icon: AppIcons.paletteFill, color: t.teal),
    child: _SchemePicker(
      selected: selected,
      followLabel: followLabel,
      onSelected: onSelected,
    ),
  );
}

sealed class _SchemeRow {
  const _SchemeRow();
}

final class _FollowRow extends _SchemeRow {
  const _FollowRow(this.label);
  final String label;
}

final class _HeaderRow extends _SchemeRow {
  const _HeaderRow(this.title);
  final String title;
}

final class _ItemRow extends _SchemeRow {
  const _ItemRow(this.scheme);
  final TerminalScheme scheme;
}

class _SchemePicker extends StatefulWidget {
  const _SchemePicker({
    required this.selected,
    required this.followLabel,
    required this.onSelected,
  });

  final String selected;
  final String followLabel;
  final ValueChanged<String> onSelected;

  @override
  State<_SchemePicker> createState() => _SchemePickerState();
}

class _SchemePickerState extends State<_SchemePicker> {
  final _searchCtrl = TextEditingController();
  String _query = '';
  late String _selected = TerminalSchemes.find(widget.selected)?.id ?? '';

  static final List<TerminalScheme> _dark = TerminalSchemes.all
      .where((s) => !s.isLight)
      .toList(growable: false);
  static final List<TerminalScheme> _light = TerminalSchemes.all
      .where((s) => s.isLight)
      .toList(growable: false);

  late List<_SchemeRow> _items = _buildItems('');

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    final normalized = value.trim().toLowerCase();
    if (normalized == _query) return;
    setState(() {
      _query = normalized;
      _items = _buildItems(normalized);
    });
  }

  List<_SchemeRow> _buildItems(String q) {
    bool hit(String label, String id) =>
        q.isEmpty ||
        label.toLowerCase().contains(q) ||
        id.toLowerCase().contains(q);

    final out = <_SchemeRow>[];
    if (hit(widget.followLabel, '')) {
      out.add(_FollowRow(widget.followLabel));
    }
    void addGroup(String header, List<TerminalScheme> schemes) {
      final matched = <TerminalScheme>[];
      for (final s in schemes) {
        if (hit(s.name, s.id)) matched.add(s);
      }
      if (matched.isEmpty) return;
      out.add(_HeaderRow(header));
      for (final s in matched) {
        out.add(_ItemRow(s));
      }
    }

    addGroup('scheme.dark'.tr, _dark);
    addGroup('scheme.light'.tr, _light);
    return out;
  }

  void _select(String id) {
    setState(() => _selected = id);
    widget.onSelected(id);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final items = _items;

    return SizedBox(
      height: (MediaQuery.sizeOf(context).height * 0.72).clamp(200.0, 640.0),
      child: Column(
        children: [
          AppTextField(
            controller: _searchCtrl,
            hint: 'scheme.search'.tr,
            dense: true,
            prefix: AppIcon(
              AppIcons.search,
              size: 15,
              color: t.mutedForeground,
            ),
            onChanged: _onQueryChanged,
          ),
          const SizedBox(height: AppSpacing.sm),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Text(
                      'scheme.noResults'.tr,
                      style: TextStyle(color: t.mutedForeground),
                    ),
                  )
                : ListView.builder(
                    itemCount: items.length,
                    cacheExtent: 300,
                    itemBuilder: (context, i) => _buildRow(context, t, items[i]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildRow(BuildContext context, AppTokens t, _SchemeRow row) {
    return switch (row) {
      _FollowRow(:final label) => _SchemeTile(
        selected: _selected.isEmpty,
        chip: const _SchemeChip(
          background: TerminalPalette.background,
          foreground: TerminalPalette.foreground,
        ),
        title: label,
        onTap: () => _select(''),
      ),
      _HeaderRow(:final title) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
        child: Text(
          title,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: t.mutedForeground,
            letterSpacing: 0.3,
          ),
        ),
      ),
      _ItemRow(:final scheme) => _SchemeTile(
        selected: _selected == scheme.id,
        chip: _SchemeChip(
          background: scheme.background,
          foreground: scheme.foreground,
        ),
        title: scheme.name,
        strip: _AnsiStrip(scheme: scheme),
        onTap: () => _select(scheme.id),
      ),
    };
  }
}

/// V2 scheme-item：选中态带 primarySoft 底 + primaryRing 描边，单层轻量化绘制。
class _SchemeTile extends StatelessWidget {
  const _SchemeTile({
    required this.selected,
    required this.chip,
    required this.title,
    this.strip,
    required this.onTap,
  });

  final bool selected;
  final Widget chip;
  final String title;
  final Widget? strip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selected ? t.primaryContainer : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected
                ? t.primary.withValues(alpha: 0.42)
                : Colors.transparent,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            child: Row(
              children: [
                chip,
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: selected ? t.primary : t.foreground,
                        ),
                      ),
                      if (strip != null) ...[
                        const SizedBox(height: 5),
                        strip!,
                      ],
                    ],
                  ),
                ),
                if (selected) ...[
                  const SizedBox(width: 8),
                  AppIcon(
                    AppIcons.check,
                    size: 16,
                    color: t.primary,
                    preserveColor: true,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 色样几何（V2 36×30 「Aa」小样方块、16 色单次绘制条）。
const double _chipWidth = 36;
const double _chipHeight = 30;
const double _dotSize = 6;
const double _dotGap = 2.5;
const double _stripPadX = 4;
const double _stripPadY = 3;

/// 方案小样：底色上一枚前景色「Aa」（桌面端选择器触发行同款）。
class _SchemeChip extends StatelessWidget {
  const _SchemeChip({required this.background, required this.foreground});

  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: _chipWidth,
      height: _chipHeight,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: context.tokens.border),
      ),
      alignment: Alignment.center,
      child: Text(
        'Aa',
        style: TextStyle(
          fontFamily: 'JetBrains Mono',
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          height: 1,
          color: foreground,
        ),
      ),
    );
  }
}

/// 16 色小条：单次 CustomPaint 绘制背景 + 16 个圆角色块，替代 17 个嵌套 Container。
class _AnsiStrip extends StatelessWidget {
  const _AnsiStrip({required this.scheme});

  final TerminalScheme scheme;

  static const double _width =
      _stripPadX * 2 + 16 * _dotSize + 15 * _dotGap;
  static const double _height = _stripPadY * 2 + _dotSize;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(_width, _height),
      painter: _AnsiStripPainter(
        background: scheme.background,
        colors: scheme.ansi16,
      ),
    );
  }
}

class _AnsiStripPainter extends CustomPainter {
  const _AnsiStripPainter({required this.background, required this.colors});

  final Color background;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = background;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Offset.zero & size,
        const Radius.circular(AppRadius.xs),
      ),
      bgPaint,
    );
    final dotPaint = Paint();
    var x = _stripPadX;
    for (var i = 0; i < colors.length; i++) {
      dotPaint.color = colors[i];
      // 6×6 色块直接 drawRect，免除每行 16 次 Impeller RRect 细分，显著降低滚动期 GPU 耗时。
      canvas.drawRect(
        Rect.fromLTWH(x, _stripPadY, _dotSize, _dotSize),
        dotPaint,
      );
      x += _dotSize + _dotGap;
    }
  }

  @override
  bool shouldRepaint(_AnsiStripPainter oldDelegate) =>
      oldDelegate.background != background || !identical(oldDelegate.colors, colors);
}
