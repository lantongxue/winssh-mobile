import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:forui/forui.dart';

import 'field.dart';
import 'icon.dart';
import 'icons.dart';
import 'list_item.dart';
import 'sheet.dart';
import 'style.dart';
import 'theme.dart';
import 'tokens.dart';

class AppSelectOption<T> {
  const AppSelectOption({
    required this.value,
    required this.label,
    this.subtitle,
    this.icon,
  });

  final T value;
  final String label;
  final String? subtitle;
  final String? icon;
}

/// ui/Select：Material 与 Miuix 选择控件 + 统一 sheet 选择
///（§7.0：不用平台原生 Select 弹层，双端同一 sheet 形态）。
class AppSelect<T> extends StatelessWidget {
  const AppSelect({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.label,
    this.hint,
    this.error,
    this.enabled = true,
  });

  final T? value;
  final List<AppSelectOption<T>> options;
  final ValueChanged<T> onChanged;
  final String? label;
  final String? hint;
  final String? error;
  final bool enabled;

  AppSelectOption<T>? get _selected {
    for (final o in options) {
      if (o.value == value) return o;
    }
    return null;
  }

  Future<void> _open(BuildContext context) async {
    final result = await showAppSheet<T>(
      context,
      title: label ?? hint,
      child: Builder(
        builder: (sheetCtx) => ListView(
          shrinkWrap: true,
          children: [
            for (final o in options)
              AppListItem(
                leading: o.icon == null
                    ? null
                    : AppIcon(o.icon!, size: AppIconSize.md),
                title: o.label,
                subtitle: o.subtitle,
                selected: o.value == value,
                trailing: o.value == value
                    ? AppIcon(
                        AppIcons.check,
                        size: AppIconSize.sm,
                        color: sheetCtx.tokens.primary,
                      )
                    : null,
                onTap: () => Navigator.of(sheetCtx).pop(o.value),
              ),
          ],
        ),
      ),
    );
    if (result != null) onChanged(result);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final selected = _selected;
    // Forui 体系：原版 FTappable + RoundedSuperellipseBorder 描边触发框 + FLabel 标签校验。
    if (AppStyle.isForui(context)) {
      return ForuiThemeBridge(
        child: Builder(
          builder: (fCtx) {
            final fTheme = fCtx.theme;
            final fc = fTheme.colors;
            final borderColor = error != null ? fc.error : fc.border;
            final trigger = FTappable(
              onPress: enabled ? () => _open(context) : null,
              builder: (_, variants, _) {
                final hovered =
                    variants.contains(FTappableVariant.hovered) ||
                    variants.contains(FTappableVariant.pressed);
                return DecoratedBox(
                  decoration: ShapeDecoration(
                    color: hovered ? fc.secondary : fc.background,
                    shape: RoundedSuperellipseBorder(
                      borderRadius: fTheme.style.borderRadius.md,
                      side: BorderSide(
                        color: borderColor,
                        width: fTheme.style.borderWidth,
                      ),
                    ),
                  ),
                  child: SizedBox(
                    height: 44,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              selected?.label ?? hint ?? 'Select',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: fTheme.typography.body.sm.copyWith(
                                color: selected == null
                                    ? fc.mutedForeground
                                    : fc.foreground,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          AppIcon(
                            AppIcons.chevronDown,
                            size: AppIconSize.sm,
                            color: fc.mutedForeground,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
            return AppField(label: label, error: error, child: trigger);
          },
        ),
      );
    }
    // HyperOS 体系：原版 MiuixSurface（16 超椭圆 + secondaryContainer）+ MiuixDropdownArrowEndAction。
    Widget picker;
    if (AppStyle.isMiuix(context)) {
      final theme = MiuixTheme.of(context);
      final mc = theme.colors;
      picker = MiuixSurface(
        color: mc.secondaryContainer,
        cornerRadius: MiuixTextFieldDefaults.cornerRadius,
        enabled: enabled,
        onPressed: enabled ? () => _open(context) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Expanded(
                child: MiuixText(
                  selected?.label ?? hint ?? 'Select',
                  style: theme.textStyles.body1,
                  color: selected == null
                      ? mc.onSecondaryContainer
                      : mc.onBackground,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              MiuixDropdownArrowEndAction(
                actionColor: enabled
                    ? mc.onSurfaceVariantActions
                    : mc.disabledOnSurface,
              ),
            ],
          ),
        ),
      );
      if (error != null) {
        picker = DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: ShapeDecoration(
            shape: MiuixSquircleBorder(
              cornerRadius: MiuixTextFieldDefaults.cornerRadius,
              side: BorderSide(color: mc.error, width: 1.5),
            ),
          ),
          child: picker,
        );
      }
      return AppField(label: label, error: error, child: picker);
    }
    // 经典体系（V2 现代极简）：凹陷选择井（12 圆角 + t.muted 底 + 1px t.border 描边）。
    picker = InkWell(
      onTap: enabled ? () => _open(context) : null,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        decoration: BoxDecoration(
          color: t.muted,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: t.border),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                selected?.label ?? hint ?? 'Select',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppFontSize.body,
                  color: selected == null ? t.mutedForeground : t.foreground,
                ),
              ),
            ),
            AppIcon(
              AppIcons.chevronDown,
              size: AppIconSize.sm,
              color: t.mutedForeground,
            ),
          ],
        ),
      ),
    );
    if (error != null) {
      picker = Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: t.destructive),
        ),
        child: picker,
      );
    }
    return AppField(label: label, error: error, child: picker);
  }
}
