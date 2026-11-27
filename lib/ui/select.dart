import 'package:flutter/material.dart';

import 'field.dart';
import 'icon.dart';
import 'icons.dart';
import 'list_item.dart';
import 'sheet.dart';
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

/// ui/Select：手机统一 sheet 选择（§7.0：不用平台原生 Select 弹层）。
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
      child: ListView(
        shrinkWrap: true,
        children: [
          for (final o in options)
            AppListItem(
              height: 52,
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
                      color: context.tokens.primary,
                    )
                  : null,
              onTap: () => Navigator.of(context).pop(o.value),
            ),
        ],
      ),
    );
    if (result != null) onChanged(result);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final selected = _selected;
    return AppField(
      label: label,
      error: error,
      child: Material(
        color: t.card,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: InkWell(
          onTap: enabled ? () => _open(context) : null,
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: error != null ? t.destructive : t.input),
            ),
            child: Row(
              children: [
                if (selected?.icon != null) ...[
                  AppIcon(
                    selected!.icon!,
                    size: AppIconSize.sm,
                    color: t.mutedForeground,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                ],
                Expanded(
                  child: Text(
                    selected?.label ?? hint ?? '',
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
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
        ),
      ),
    );
  }
}