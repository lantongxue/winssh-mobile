import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'icon_button.dart';
import 'icons.dart';
import 'style.dart';
import 'surface.dart';
import 'tokens.dart';

/// ui/Field：label + 控件 + 说明 + error（§7.5），错误内联不用 Toast（§5.9）。
class AppField extends StatelessWidget {
  const AppField({
    super.key,
    this.label,
    this.required = false,
    this.error,
    this.helper,
    required this.child,
  });

  final String? label;
  final bool required;
  final String? error;
  final String? helper;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label != null) ...[
          Text.rich(
            TextSpan(
              text: label!,
              children: [
                if (required)
                  TextSpan(
                    text: ' *',
                    style: TextStyle(color: t.destructive),
                  ),
              ],
            ),
            style: textTheme.labelMedium?.copyWith(
              color: t.mutedForeground,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 6),
        ],
        child,
        if (error != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            error!,
            style: textTheme.labelSmall?.copyWith(color: t.destructive),
          ),
        ] else if (helper != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            helper!,
            style: textTheme.labelSmall?.copyWith(color: t.mutedForeground),
          ),
        ],
      ],
    );
  }
}

/// ui/Input：双体系输入框。
/// - [prefix]：左侧前置图标（V2 搜索井用左侧放大镜）。
/// - [dense]：紧凑 38pt 高度（搜索栏 / 弹层筛选）。
/// - [borderless]：V2 细线分隔表单卡内嵌无框行输入（保留 AppTextField 类型与语义）。
class AppTextField extends StatefulWidget {
  const AppTextField({
    super.key,
    this.controller,
    this.label,
    this.hint,
    this.error,
    this.helper,
    this.required = false,
    this.secure = false,
    this.keyboardType,
    this.autofocus = false,
    this.enabled = true,
    this.maxLines = 1,
    this.onChanged,
    this.onSubmitted,
    this.prefix,
    this.suffix,
    this.dense = false,
    this.borderless = false,
    this.monospace = false,
  });

  final TextEditingController? controller;
  final String? label;
  final String? hint;
  final String? error;
  final String? helper;
  final bool required;
  final bool secure;
  final TextInputType? keyboardType;
  final bool autofocus;
  final bool enabled;
  final int maxLines;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Widget? prefix;
  final Widget? suffix;
  final bool dense;
  final bool borderless;
  final bool monospace;

  @override
  State<AppTextField> createState() => _AppTextFieldState();
}

class _AppTextFieldState extends State<AppTextField> {
  bool _obscured = true;

  @override
  Widget build(BuildContext context) {
    final secure = widget.secure && _obscured;
    // V2 表单卡内嵌无框行输入：两体系一致，避免在玻璃体系的 88px 端口栏等紧凑行出现双层描边与裁剪。
    if (widget.borderless) {
      return _borderlessInput(context, secure);
    }
    final t = context.tokens;
    final isSolidGlassField = !widget.dense ||
        InheritedGlassSurfaceStyle.maybeOf(context) == GlassSurfaceStyle.solid;
    return AppField(
      label: widget.label,
      required: widget.required,
      error: widget.error,
      helper: widget.helper,
      child: AppStyle.isMiuix(context)
          ? _miuixInput(context, secure)
          : AppStyle.isClassic(context)
          ? _classicInput(context, secure)
          : GlassTextField(
              controller: widget.controller,
              placeholder: widget.hint,
              obscureText: secure,
              keyboardType: widget.keyboardType,
              autofocus: widget.autofocus,
              enabled: widget.enabled,
              maxLines: widget.secure ? 1 : widget.maxLines,
              onChanged: widget.onChanged,
              onSubmitted: widget.onSubmitted,
              // 紧凑搜索栏在页底上呈现通透玻璃井（visual-v2 .search-bar），
              // 若位于实色卡内（AppSolidScope）自动随祖先退回 solid；常规表单框保持 solid 保障阅读。
              // 页底静态背景无需 BackdropFilter 实时高斯模糊，归零 blur/frost 消除推页滑动帧掉帧。
              surfaceStyle: widget.dense ? null : GlassSurfaceStyle.solid,
              settings: isSolidGlassField
                  ? null
                  : glassStaticControlSettings(context),
              height: widget.dense ? 38 : null,
              padding: widget.dense
                  ? const EdgeInsets.symmetric(horizontal: 12, vertical: 6)
                  : const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              iconSpacing: widget.dense ? 8.0 : 10.0,
              shape: const LiquidRoundedSuperellipse(borderRadius: 12),
              textStyle: TextStyle(
                fontFamily: widget.monospace ? 'JetBrains Mono' : null,
                fontSize: widget.dense ? 13.5 : AppFontSize.body,
                color: t.foreground,
              ),
              placeholderStyle: TextStyle(
                fontSize: widget.dense ? 13.5 : AppFontSize.body,
                color: t.mutedForeground,
              ),
              prefixIcon: widget.prefix,
              suffixIcon: widget.secure
                  ? AppIconButton(
                      icon: secure ? AppIcons.eye : AppIcons.eyeOff,
                      size: 36,
                      iconSize: AppIconSize.sm,
                      onPressed: () => setState(() => _obscured = !_obscured),
                    )
                  : widget.suffix,
            ),
    );
  }

  /// V2 内嵌表单行输入（form-row）：上行微标签 + 下行无框输入，消除双层描边。
  Widget _borderlessInput(BuildContext context, bool secure) {
    final t = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.label != null) ...[
          Text.rich(
            TextSpan(
              text: widget.label!,
              children: [
                if (widget.required)
                  TextSpan(
                    text: ' *',
                    style: TextStyle(color: t.destructive),
                  ),
              ],
            ),
            style: textTheme.labelSmall?.copyWith(
              color: t.mutedForeground,
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 3),
        ],
        Row(
          children: [
            Expanded(
              child: Padding(
                // Flutter InputDecorator(isCollapsed: true) 在 IntrinsicHeight
                // 测量阶段不计入 contentPadding，导致并排主机+端口行底部溢出 4px；
                // 改由外层 Padding 承担上下 2px 留白，intrinsic 与 layout 高度一致。
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: TextField(
                  controller: widget.controller,
                  obscureText: secure,
                  keyboardType: widget.keyboardType,
                  autofocus: widget.autofocus,
                  enabled: widget.enabled,
                  maxLines: widget.secure ? 1 : widget.maxLines,
                  onChanged: widget.onChanged,
                  onSubmitted: widget.onSubmitted,
                  style: TextStyle(
                    fontFamily: widget.monospace ? 'JetBrains Mono' : null,
                    fontSize: widget.monospace ? 14 : 14.5,
                    color: t.foreground,
                  ),
                  decoration: InputDecoration(
                    hintText: widget.hint,
                    hintStyle: TextStyle(
                      color: t.mutedForeground.withValues(alpha: 0.72),
                    ),
                    isDense: true,
                    isCollapsed: true,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ),
            ),
            if (widget.secure)
              AppIconButton(
                icon: secure ? AppIcons.eye : AppIcons.eyeOff,
                size: 32,
                iconSize: 16,
                onPressed: () => setState(() => _obscured = !_obscured),
              )
            else if (widget.suffix != null)
              widget.suffix!,
          ],
        ),
        if (widget.error != null) ...[
          const SizedBox(height: 4),
          Text(
            widget.error!,
            style: textTheme.labelSmall?.copyWith(
              color: t.destructive,
              fontSize: 11.5,
            ),
          ),
        ] else if (widget.helper != null) ...[
          const SizedBox(height: 4),
          Text(
            widget.helper!,
            style: textTheme.labelSmall?.copyWith(
              color: t.mutedForeground,
              fontSize: 11.5,
            ),
          ),
        ],
      ],
    );
  }

  /// 经典体系（V2 现代极简）：凹陷输入井（12 圆角、t.muted 填充、1px t.border 描边）。
  Widget _classicInput(BuildContext context, bool secure) {
    final t = context.tokens;
    const radius = 12.0;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide(color: t.border),
    );
    return TextField(
      controller: widget.controller,
      obscureText: secure,
      keyboardType: widget.keyboardType,
      autofocus: widget.autofocus,
      enabled: widget.enabled,
      maxLines: widget.secure ? 1 : widget.maxLines,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      style: TextStyle(
        fontFamily: widget.monospace ? 'JetBrains Mono' : null,
        fontSize: widget.dense ? 13.5 : AppFontSize.body,
        color: t.foreground,
      ),
      decoration: InputDecoration(
        hintText: widget.hint,
        hintStyle: TextStyle(
          fontSize: widget.dense ? 13.5 : AppFontSize.body,
          color: t.mutedForeground,
        ),
        filled: true,
        fillColor: t.muted,
        isDense: true,
        contentPadding: EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: widget.dense ? 9 : 11,
        ),
        border: border,
        enabledBorder: border,
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: t.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: t.destructive),
        ),
        prefixIcon: widget.prefix == null
            ? null
            : Padding(
                padding: const EdgeInsets.only(left: 11, right: 8),
                child: widget.prefix,
              ),
        prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
        suffixIcon: widget.secure
            ? AppIconButton(
                icon: secure ? AppIcons.eye : AppIcons.eyeOff,
                size: 38,
                iconSize: AppIconSize.sm,
                onPressed: () => setState(() => _obscured = !_obscured),
              )
            : widget.suffix,
        suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
      ),
    );
  }

  /// HyperOS 体系：原版 MiuixTextField（16 超椭圆 + secondaryContainer 底 + 聚焦 2dp 主色框）。
  Widget _miuixInput(BuildContext context, bool secure) {
    final mc = MiuixTheme.of(context).colors;
    return MiuixTextField(
      controller: widget.controller,
      label: widget.hint ?? '',
      useLabelAsPlaceholder: true,
      obscureText: secure,
      keyboardType: widget.keyboardType,
      autofocus: widget.autofocus,
      enabled: widget.enabled,
      singleLine: widget.secure || widget.maxLines == 1,
      maxLines: widget.secure ? 1 : widget.maxLines,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      insideMargin: widget.dense
          ? const EdgeInsets.symmetric(horizontal: 12, vertical: 6)
          : MiuixTextFieldDefaults.insideMargin,
      colors: widget.error == null
          ? null
          : MiuixTextFieldColors(
              backgroundColor: mc.secondaryContainer,
              labelColor: mc.onSecondaryContainer,
              borderColor: mc.error,
            ),
      textStyle: widget.monospace
          ? TextStyle(
              fontFamily: 'JetBrains Mono',
              fontSize: widget.dense ? 14 : 15,
              color: mc.onBackground,
            )
          : null,
      leadingIcon: widget.prefix == null
          ? null
          : Padding(
              padding: const EdgeInsets.only(left: 14, right: 8),
              child: widget.prefix,
            ),
      trailingIcon: widget.secure
          ? Padding(
              padding: const EdgeInsets.only(right: 4),
              child: AppIconButton(
                icon: secure ? AppIcons.eye : AppIcons.eyeOff,
                size: 36,
                iconSize: AppIconSize.sm,
                onPressed: () => setState(() => _obscured = !_obscured),
              ),
            )
          : (widget.suffix == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: widget.suffix,
                  )),
    );
  }
}
