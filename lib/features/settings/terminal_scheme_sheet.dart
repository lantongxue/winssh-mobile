import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../ui/field.dart';
import '../../ui/icon.dart';
import '../../ui/icons.dart';
import '../../ui/list_item.dart';
import '../../ui/sheet.dart';
import '../../ui/terminal_schemes.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';

/// 终端配色选择器（设置页与终端会话共用，移植桌面端 SchemePicker 的数据与分组）：
/// 可搜索一列方案，「跟随」档独占开头，其余按深色/浅色分组（组内按名字排）。
/// 点选即生效（移动端弹层惯例，同字号滑杆）：弹层不收起，勾随点选移动，
/// 会话里弹层上方露出的终端实时换色；收起（X / 下滑）即完成。
///
/// [selected] 为当前方案 id（空串 = 跟随档；认不出的 id 落到跟随档，桌面端同语义）；
/// [followLabel] 跟随档文案（设置页「默认」/ 会话「跟随全局」）；
/// [onSelected] 点选回调，拿到的就是落库的那个 id。
Future<void> showTerminalSchemeSheet(
  BuildContext context, {
  required String selected,
  required String followLabel,
  required ValueChanged<String> onSelected,
}) {
  return showAppSheet(
    context,
    title: 'scheme.title'.tr,
    child: _SchemePicker(
      selected: selected,
      followLabel: followLabel,
      onSelected: onSelected,
    ),
  );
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

  late final List<TerminalScheme> _dark = TerminalSchemes.all
      .where((s) => !s.isLight)
      .toList();
  late final List<TerminalScheme> _light = TerminalSchemes.all
      .where((s) => s.isLight)
      .toList();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _select(String id) {
    setState(() => _selected = id);
    widget.onSelected(id);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final q = _query.trim().toLowerCase();
    // 名字或 id 都算匹配（桌面端同语义：从 alacritty 过来的人按 id 想得起它）。
    bool hit(String label, String id) =>
        q.isEmpty ||
        label.toLowerCase().contains(q) ||
        id.toLowerCase().contains(q);

    final rows = <Widget>[];
    if (hit(widget.followLabel, '')) {
      rows.add(
        AppListItem(
          leading: _SchemeChip(
            background: TerminalPalette.background,
            foreground: TerminalPalette.foreground,
          ),
          title: widget.followLabel,
          trailing: _selected.isEmpty
              ? AppIcon(AppIcons.check, size: 16, color: t.primary)
              : null,
          selected: _selected.isEmpty,
          onTap: () => _select(''),
        ),
      );
    }
    void addGroup(String header, List<TerminalScheme> schemes) {
      final matched = schemes.where((s) => hit(s.name, s.id)).toList();
      if (matched.isEmpty) return;
      rows.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            AppSpacing.xs,
          ),
          child: Text(
            header,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: t.mutedForeground),
          ),
        ),
      );
      for (final s in matched) {
        rows.add(
          AppListItem(
            leading: _SchemeChip(
              background: s.background,
              foreground: s.foreground,
            ),
            title: s.name,
            subtitleWidget: _AnsiStrip(scheme: s),
            trailing: _selected == s.id
                ? AppIcon(AppIcons.check, size: 16, color: t.primary)
                : null,
            selected: _selected == s.id,
            onTap: () => _select(s.id),
          ),
        );
      }
    }

    addGroup('scheme.dark'.tr, _dark);
    addGroup('scheme.light'.tr, _light);
    if (rows.isEmpty) {
      rows.add(
        Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Text(
            'scheme.noResults'.tr,
            style: TextStyle(color: t.mutedForeground),
          ),
        ),
      );
    }

    return SizedBox(
      height: (MediaQuery.sizeOf(context).height * 0.72).clamp(200.0, 640.0),
      child: Column(
        children: [
          AppTextField(
            controller: _searchCtrl,
            hint: 'scheme.search'.tr,
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: AppSpacing.sm),
          Expanded(
            child: ListView.builder(
              itemCount: rows.length,
              itemBuilder: (_, i) => rows[i],
            ),
          ),
        ],
      ),
    );
  }
}

/// 色样几何（内容尺寸而非布局 token，单源在此；桌面端选择器色点同规格思路）：
/// 「Aa」小样方块、16 色点阵的点径/点距/内边距。圆角/字号/间距仍走 token。
const double _chipSize = 28;
const double _dotSize = 6;
const double _dotGap = 2;
const double _stripPadding = 3;

/// 方案小样：底色上一枚前景色「Aa」（桌面端选择器触发行同款）。
class _SchemeChip extends StatelessWidget {
  const _SchemeChip({required this.background, required this.foreground});

  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: _chipSize,
      height: _chipSize,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: context.tokens.border),
      ),
      alignment: Alignment.center,
      child: Text(
        'Aa',
        style: TextStyle(
          fontFamily: 'JetBrains Mono',
          fontSize: AppFontSize.caption,
          height: 1,
          color: foreground,
        ),
      ),
    );
  }
}

/// 16 色小条铺在方案底色上：一行同时看见底色与整份 ANSI 调色板。
class _AnsiStrip extends StatelessWidget {
  const _AnsiStrip({required this.scheme});

  final TerminalScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.all(_stripPadding),
        decoration: BoxDecoration(
          color: scheme.background,
          borderRadius: BorderRadius.circular(AppRadius.xs),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < scheme.ansi16.length; i++)
              Container(
                width: _dotSize,
                height: _dotSize,
                margin: EdgeInsets.only(right: i == 15 ? 0 : _dotGap),
                decoration: BoxDecoration(
                  color: scheme.ansi16[i],
                  borderRadius: BorderRadius.circular(_dotSize / 4),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
