import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:forui/forui.dart';
import 'package:get/get.dart';

import '../../engine/api.dart';
import '../../state/hosts_controller.dart';
import '../../ui/button.dart';
import '../../ui/field.dart';
import '../../ui/icon.dart';
import '../../ui/icon_tile.dart';
import '../../ui/icons.dart';
import '../../ui/list_item.dart';
import '../../ui/sheet.dart';
import '../../ui/style.dart';
import '../../ui/surface.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';

/// 分组选择底部弹层，复用默认 Material 与 MIUIX 两套控件。
Future<int?> showGroupPickerSheet(
  BuildContext context, {
  required int? selectedGroupId,
  bool allowCreate = true,
}) {
  final t = context.tokens;
  return showAppSheet<int>(
    context,
    title: 'edit.groupHint'.tr,
    leading: AppIconTile(icon: AppIcons.folderFill, color: t.coral),
    child: _GroupPickerBody(
      selectedGroupId: selectedGroupId,
      allowCreate: allowCreate,
    ),
  );
}

class _GroupPickerBody extends StatefulWidget {
  const _GroupPickerBody({
    required this.selectedGroupId,
    required this.allowCreate,
  });

  final int? selectedGroupId;
  final bool allowCreate;

  @override
  State<_GroupPickerBody> createState() => _GroupPickerBodyState();
}

class _GroupPickerBodyState extends State<_GroupPickerBody> {
  static const int _searchThreshold = 6;

  final _searchCtrl = TextEditingController();
  final _createCtrl = TextEditingController();

  String _query = '';
  bool _showComposer = false;
  bool _creating = false;
  String? _createError;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _createCtrl.dispose();
    super.dispose();
  }

  void _selectGroup(int id) {
    HapticFeedback.selectionClick();
    Navigator.of(context).pop(id);
  }

  void _openComposer() {
    setState(() {
      _showComposer = true;
      _createError = null;
    });
  }

  void _cancelComposer() {
    FocusScope.of(context).unfocus();
    setState(() {
      _showComposer = false;
      _createError = null;
      _createCtrl.clear();
    });
  }

  String? _validateGroupName(String value, List<HostGroup> groups) {
    if (value.isEmpty) return 'edit.groupNameEmpty'.tr;
    final lower = value.toLowerCase();
    if (groups.any((g) => g.name.toLowerCase() == lower)) {
      return 'edit.groupNameExists'.tr;
    }
    return null;
  }

  Future<void> _createAndSelect(String rawName) async {
    if (_creating) return;
    final hosts = Get.find<HostsController>();
    final name = rawName.trim();
    final error = _validateGroupName(name, hosts.groups);
    if (error != null) {
      setState(() => _createError = error);
      return;
    }
    setState(() {
      _creating = true;
      _createError = null;
    });
    try {
      final created = await Engine.instance.hosts.createGroup(name);
      await hosts.load();
      HapticFeedback.lightImpact();
      if (!mounted) return;
      Navigator.of(context).pop(created.id);
    } finally {
      if (mounted) {
        setState(() => _creating = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final hosts = Get.find<HostsController>();
    final style = AppStyle.of(context);
    final isClassic = style == VisualStyle.classic;
    final isMiuix = style == VisualStyle.miuix;
    final listMaxHeight = (MediaQuery.sizeOf(context).height * 0.44).clamp(
      160.0,
      360.0,
    );

    return Obx(() {
      final allGroups = hosts.groups.toList(growable: false);
      final counts = <int, int>{};
      for (final h in hosts.hosts) {
        counts[h.groupId] = (counts[h.groupId] ?? 0) + 1;
      }

      final showSearch = allGroups.length >= _searchThreshold;
      final normalizedQuery = _query.trim().toLowerCase();
      final filtered = normalizedQuery.isEmpty
          ? allGroups
          : allGroups
                .where((g) {
                  final label = g.name.isEmpty ? 'hosts.ungrouped'.tr : g.name;
                  return label.toLowerCase().contains(normalizedQuery);
                })
                .toList(growable: false);

      final canQuickCreateFromSearch =
          widget.allowCreate &&
          filtered.isEmpty &&
          _query.trim().isNotEmpty &&
          _validateGroupName(_query.trim(), allGroups) == null;
      final showBottomCreateSection =
          widget.allowCreate && (_showComposer || !canQuickCreateFromSearch);

      final createSection = _showComposer
          ? _InlineGroupComposer(
              controller: _createCtrl,
              error: _createError,
              creating: _creating,
              onChanged: () {
                if (_createError != null) {
                  setState(() => _createError = null);
                }
              },
              onCancel: _cancelComposer,
              onSubmit: () => _createAndSelect(_createCtrl.text),
            )
          : AppSolidScope(
              child: AppButton(
                label: 'edit.newGroup'.tr,
                icon: AppIcons.folderPlus,
                variant: AppButtonVariant.secondary,
                expanded: true,
                onPressed: _openComposer,
              ),
            );

      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showSearch) ...[
            AppSolidScope(
              child: AppTextField(
                controller: _searchCtrl,
                hint: 'group.searchHint'.tr,
                dense: true,
                prefix: AppIcon(
                  AppIcons.search,
                  size: 15,
                  color: t.mutedForeground,
                ),
                suffix: _query.isEmpty
                    ? null
                    : GestureDetector(
                        onTap: () {
                          _searchCtrl.clear();
                          setState(() => _query = '');
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: AppIcon(
                            AppIcons.x,
                            size: 13,
                            color: t.mutedForeground,
                          ),
                        ),
                      ),
                onChanged: (v) {
                  if (v != _query) setState(() => _query = v);
                },
              ),
            ),
            const SizedBox(height: 12),
          ],
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: listMaxHeight),
              child: filtered.isEmpty
                  ? _EmptySearchState(
                      query: _query.trim(),
                      allowCreate: canQuickCreateFromSearch,
                      creating: _creating,
                      onQuickCreate: () => _createAndSelect(_query.trim()),
                    )
                  : _GroupedListSurface(
                      child: ListView.separated(
                        shrinkWrap: true,
                        padding: EdgeInsets.zero,
                        itemCount: filtered.length,
                        separatorBuilder: (_, index) {
                          if (isMiuix) {
                            final adjacentSelected =
                                filtered[index].id == widget.selectedGroupId ||
                                filtered[index + 1].id ==
                                    widget.selectedGroupId;
                            if (adjacentSelected) {
                              return const SizedBox(height: 2);
                            }
                            return const Padding(
                              padding: EdgeInsets.only(left: 56, right: 16),
                              child: MiuixHorizontalDivider(),
                            );
                          }
                          return style == VisualStyle.forui
                              ? Padding(
                                  padding: const EdgeInsets.only(
                                    left: 56,
                                    right: AppSpacing.lg,
                                  ),
                                  child: FDivider(
                                    style: FDividerStyleDelta.delta(
                                      color: t.dividerHairline,
                                      padding: EdgeInsetsGeometryDelta.value(
                                        EdgeInsets.zero,
                                      ),
                                    ),
                                  ),
                                )
                              : Divider(
                                  height: 1,
                                  indent: 56,
                                  endIndent: AppSpacing.lg,
                                  color: t.dividerHairline,
                                );
                        },
                        itemBuilder: (context, index) {
                          final g = filtered[index];
                          final name = g.name.isEmpty
                              ? 'hosts.ungrouped'.tr
                              : g.name;
                          final count = counts[g.id] ?? 0;
                          final subtitle = count == 0
                              ? 'group.empty'.tr
                              : 'group.hostCount'.trParams({'count': '$count'});
                          final selected = widget.selectedGroupId == g.id;
                          return _GroupRow(
                            name: name,
                            subtitle: subtitle,
                            selected: selected,
                            isClassic: isClassic,
                            onTap: () => _selectGroup(g.id),
                          );
                        },
                      ),
                    ),
            ),
          ),
          if (showBottomCreateSection) ...[
            const SizedBox(height: 12),
            AnimatedSize(
              duration: AppMotion.of(context, AppMotion.normal),
              curve: AppMotion.curve,
              alignment: Alignment.topCenter,
              child: createSection,
            ),
          ],
        ],
      );
    });
  }
}

/// 弹层内分组列表容器。
class _GroupedListSurface extends StatelessWidget {
  const _GroupedListSurface({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (AppStyle.isForui(context)) {
      return ForuiThemeBridge(
        child: FCard(
          clipBehavior: Clip.antiAlias,
          child: AppListCardScope(child: child),
        ),
      );
    }
    if (AppStyle.isMiuix(context)) {
      return ClipPath(
        clipper: const ShapeBorderClipper(
          shape: MiuixSquircleBorder(cornerRadius: 16),
        ),
        child: MiuixCard(child: child),
      );
    }
    final t = context.tokens;
    return Material(
      color: t.card,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        side: BorderSide(color: t.cardBorder),
      ),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: t.topGlow)),
        ),
        child: child,
      ),
    );
  }
}

/// 单条分组行。
class _GroupRow extends StatelessWidget {
  const _GroupRow({
    required this.name,
    required this.subtitle,
    required this.selected,
    required this.isClassic,
    required this.onTap,
  });

  final String name;
  final String subtitle;
  final bool selected;
  final bool isClassic;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final leading = AppIconTile(
      icon: AppIcons.folderFill,
      color: selected ? t.primary : t.coral,
      size: isClassic ? 30 : 32,
    );
    final trailing = selected
        ? AppIcon(
            AppIcons.check,
            size: 17,
            color: t.primary,
            preserveColor: true,
          )
        : null;

    return AppListItem(
      leading: leading,
      title: name,
      subtitle: subtitle,
      selected: selected,
      trailing: trailing,
      onTap: onTap,
    );
  }
}

/// 弹层内联新建分组卡片。
class _InlineGroupComposer extends StatelessWidget {
  const _InlineGroupComposer({
    required this.controller,
    required this.error,
    required this.creating,
    required this.onChanged,
    required this.onCancel,
    required this.onSubmit,
  });

  final TextEditingController controller;
  final String? error;
  final bool creating;
  final VoidCallback onChanged;
  final VoidCallback onCancel;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final form = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'edit.newGroup'.tr,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: t.mutedForeground,
          ),
        ),
        const SizedBox(height: 8),
        AppTextField(
          controller: controller,
          hint: 'edit.groupNameHint'.tr,
          error: error,
          dense: true,
          autofocus: true,
          onChanged: (_) => onChanged(),
          onSubmitted: (_) => onSubmit(),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: AppButton(
                label: 'common.cancel'.tr,
                variant: AppButtonVariant.secondary,
                size: AppButtonSize.sm,
                expanded: true,
                onPressed: creating ? null : onCancel,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: AppButton(
                label: 'group.createAndSelect'.tr,
                size: AppButtonSize.sm,
                expanded: true,
                loading: creating,
                onPressed: onSubmit,
              ),
            ),
          ],
        ),
      ],
    );

    if (AppStyle.isForui(context)) {
      return ForuiThemeBridge(
        child: FCard(
          child: Padding(padding: const EdgeInsets.all(14), child: form),
        ),
      );
    }
    if (AppStyle.isMiuix(context)) {
      return MiuixCard(insideMargin: const EdgeInsets.all(14), child: form);
    }
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: t.cardBorder),
      ),
      child: form,
    );
  }
}

class _EmptySearchState extends StatelessWidget {
  const _EmptySearchState({
    required this.query,
    required this.allowCreate,
    required this.creating,
    required this.onQuickCreate,
  });

  final String query;
  final bool allowCreate;
  final bool creating;
  final VoidCallback onQuickCreate;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(
            AppIcons.folder,
            size: 24,
            color: t.mutedForeground.withValues(alpha: 0.65),
          ),
          const SizedBox(height: 8),
          Text(
            'group.noResults'.tr,
            style: TextStyle(fontSize: 13, color: t.mutedForeground),
          ),
          if (allowCreate) ...[
            const SizedBox(height: 12),
            AppSolidScope(
              child: AppButton(
                label: 'group.createWithName'.trParams({'name': query}),
                icon: AppIcons.folderPlus,
                variant: AppButtonVariant.primary,
                size: AppButtonSize.sm,
                loading: creating,
                onPressed: onQuickCreate,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
