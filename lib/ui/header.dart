import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:forui/forui.dart';
import 'package:get/get.dart';

import 'icon_button.dart';
import 'icons.dart';
import 'style.dart';
import 'theme.dart';
import 'tokens.dart';

/// ui/AppHeader：双体系页头（Classic 现代极简 / Miuix HyperOS），
/// 支持返回/自定义 leading、标题旁徽标（titleTrailing）、副标题前状态点（subtitleLeading）、
/// 居中标题（centerTitle）与 V2 底部 1px 细分隔线（bordered）。
class AppHeader extends StatelessWidget implements PreferredSizeWidget {
  const AppHeader({
    super.key,
    required this.title,
    this.titleTrailing,
    this.subtitle,
    this.subtitleLeading,
    this.actions = const [],
    this.leading,
    this.leadingWidth,
    this.showBack = false,
    this.large = false,
    this.centerTitle = false,
    this.bordered = false,
    this.backgroundColor,
    this.foregroundColor,
    this.systemOverlayStyle,
    this.onBack,
  });

  final String title;
  final Widget? titleTrailing;
  final String? subtitle;
  final Widget? subtitleLeading;
  final List<Widget> actions;
  final Widget? leading;
  final double? leadingWidth;
  final bool showBack;
  final bool large;
  final bool centerTitle;
  final bool bordered;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final SystemUiOverlayStyle? systemOverlayStyle;
  final VoidCallback? onBack;

  @override
  Size get preferredSize => Size.fromHeight(
    (subtitle != null ? 60 : (large ? 52 : kToolbarHeight)) +
        (bordered ? 1 : 0),
  );

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final fg = foregroundColor ?? t.foreground;
    final textTheme = Theme.of(context).textTheme;
    final titleText = Text(
      title,
      overflow: TextOverflow.ellipsis,
      style: (large ? textTheme.headlineSmall : textTheme.titleMedium)
          ?.copyWith(
            color: fg,
            fontSize: large ? 24 : 16,
            fontWeight: large ? FontWeight.w700 : FontWeight.w600,
            letterSpacing: large ? -0.55 : -0.2,
          ),
    );
    final titleRow = titleTrailing == null
        ? titleText
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: titleText),
              const SizedBox(width: AppSpacing.sm),
              titleTrailing!,
            ],
          );
    final subtitleWidget = subtitle == null
        ? null
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (subtitleLeading != null) ...[
                subtitleLeading!,
                const SizedBox(width: 5),
              ],
              Flexible(
                child: Text(
                  subtitle!,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(
                    fontSize: 11.5,
                    color: foregroundColor != null
                        ? fg.withValues(alpha: 0.72)
                        : t.mutedForeground,
                  ),
                ),
              ),
            ],
          );
    final titleColumn = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: centerTitle
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        titleRow,
        if (subtitleWidget != null) ...[
          const SizedBox(height: 1),
          subtitleWidget,
        ],
      ],
    );
    final effectiveLeading =
        leading ??
        (showBack
            ? AppIconButton(
                icon: AppIcons.chevronLeft,
                color: fg,
                tooltip: 'common.back'.tr,
                // 页面都在嵌套导航栈内；pop 页面所在的最近 Navigator。
                onPressed:
                    onBack ?? () => Navigator.maybeOf(context)?.maybePop(),
              )
            : null);

    // Forui 体系：主 Tab 页用原版 FHeader（左对齐 display.xl2 大标题），
    // 二级页用原版 FHeader.nested（居中/左对齐 display.xl + prefixes/suffixes）；
    // 完整保留 Forui 的字阶、SafeArea 与清晰 1px FDivider 边界。
    if (AppStyle.isForui(context)) {
      final currentBrightness = Theme.of(context).brightness;
      final headerBrightness = backgroundColor == null
          ? currentBrightness
          : (backgroundColor!.computeLuminance() < 0.5
                ? Brightness.dark
                : Brightness.light);
      final fTheme = ForuiThemeBridge.themeFor(headerBrightness);
      final fc = fTheme.colors;
      final effectiveFg = foregroundColor ?? fc.foreground;
      final subColor = foregroundColor != null
          ? foregroundColor!.withValues(alpha: 0.72)
          : fc.mutedForeground;

      final fTitle = titleTrailing == null
          ? Text(title, maxLines: 1, overflow: TextOverflow.ellipsis)
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                titleTrailing!,
              ],
            );

      final fTitleBlock = subtitle == null
          ? fTitle
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: (centerTitle && !large)
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              children: [
                fTitle,
                const SizedBox(height: 2),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (subtitleLeading != null) ...[
                      subtitleLeading!,
                      const SizedBox(width: 5),
                    ],
                    Flexible(
                      child: Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: fTheme.typography.body.xs.copyWith(
                          color: subColor,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );

      final headerStyle = FHeaderStyleDelta.delta(
        systemOverlayStyle: systemOverlayStyle,
        decoration: backgroundColor == null
            ? null
            : DecorationDelta.value(BoxDecoration(color: backgroundColor)),
        titleTextStyle: foregroundColor == null
            ? null
            : TextStyleDelta.delta(color: effectiveFg),
        actionSpacing: 4,
      );

      final Widget fBar;
      if (large && effectiveLeading == null) {
        fBar = FHeader(
          style: headerStyle,
          title: fTitleBlock,
          suffixes: actions,
        );
      } else {
        fBar = FHeader.nested(
          style: headerStyle,
          titleAlignment: centerTitle
              ? Alignment.center
              : AlignmentDirectional.centerStart,
          prefixes: effectiveLeading == null ? const [] : [effectiveLeading],
          title: fTitleBlock,
          suffixes: actions,
        );
      }

      Widget result = bordered
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                fBar,
                FDivider(
                  style: FDividerStyleDelta.delta(
                    color: fc.border,
                    padding: EdgeInsetsGeometryDelta.value(EdgeInsets.zero),
                  ),
                ),
              ],
            )
          : fBar;

      if (backgroundColor != null) {
        result = ColoredBox(color: backgroundColor!, child: result);
      }
      return ForuiThemeBridge(brightness: headerBrightness, child: result);
    }

    // HyperOS 体系：主 Tab 页用原版 MiuixTopAppBar（32sp 大标题），
    // 二级页用原版 MiuixSmallTopAppBar（居中 title3）；保留库自身色彩、间距与排版。
    if (AppStyle.isMiuix(context)) {
      final currentBrightness = Theme.of(context).brightness;
      final headerBrightness = backgroundColor == null
          ? currentBrightness
          : (backgroundColor!.computeLuminance() < 0.5
                ? Brightness.dark
                : Brightness.light);
      final miuixTheme = MiuixThemeData.of(
        headerBrightness,
        fontWeightAdjustment: (MediaQuery.maybeBoldTextOf(context) ?? false)
            ? 100
            : 0,
      );
      final mc = miuixTheme.colors;
      final subColor = foregroundColor != null
          ? foregroundColor!.withValues(alpha: 0.72)
          : mc.onSurfaceVariantSummary;

      Widget bar;
      if (large) {
        final mergedActions = <Widget>[
          ?titleTrailing,
          if (titleTrailing != null && actions.isNotEmpty)
            const SizedBox(width: 6),
          ...actions,
        ];
        bar = MiuixTopAppBar(
          title: title,
          subtitle: subtitle ?? '',
          color: backgroundColor,
          titleColor: foregroundColor,
          largeTitleColor: foregroundColor,
          subtitleColor: foregroundColor != null ? subColor : null,
          navigationIcon: effectiveLeading,
          actions: mergedActions.isEmpty ? null : mergedActions,
          bottomContent: bordered ? const MiuixHorizontalDivider() : null,
        );
      } else {
        final leftOcc = effectiveLeading == null
            ? 0.0
            : (leadingWidth ?? MiuixIconButtonDefaults.minWidth) +
                  MiuixTopAppBarDefaults.navigationIconPadding +
                  6;
        final rightOcc = actions.isEmpty
            ? 0.0
            : actions.length * 42.0 + MiuixTopAppBarDefaults.actionIconPadding;
        final safeTitlePad = math
            .max(
              MiuixTopAppBarDefaults.titlePadding,
              math.max(leftOcc, rightOcc),
            )
            .clamp(MiuixTopAppBarDefaults.titlePadding, 124.0);
        final hasCustomSubtitle =
            subtitle != null && subtitle!.isNotEmpty && subtitleLeading != null;
        final bottomParts = <Widget>[
          if (hasCustomSubtitle)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                MiuixTopAppBarDefaults.titlePadding,
                0,
                MiuixTopAppBarDefaults.titlePadding,
                MiuixTopAppBarDefaults.subtitleBottomPadding,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  subtitleLeading!,
                  const SizedBox(width: 5),
                  Flexible(
                    child: MiuixText(
                      subtitle!,
                      style: miuixTheme.textStyles.body2,
                      color: subColor,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          if (bordered) const MiuixHorizontalDivider(),
        ];
        bar = MiuixSmallTopAppBar(
          title: title,
          subtitle: hasCustomSubtitle ? '' : (subtitle ?? ''),
          color: backgroundColor,
          titleColor: foregroundColor,
          subtitleColor: foregroundColor != null ? subColor : null,
          navigationIcon: effectiveLeading,
          actions: actions.isEmpty ? null : actions,
          titlePadding: safeTitlePad,
          bottomContent: bottomParts.isEmpty
              ? null
              : (bottomParts.length == 1
                    ? bottomParts.first
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: bottomParts,
                      )),
        );
      }
      if (headerBrightness != currentBrightness ||
          MiuixTheme.maybeOf(context) == null) {
        bar = MiuixTheme(data: miuixTheme, child: bar);
      }
      return bar;
    }

    // 经典体系（V2 现代极简）：实色页头，二级页可开启底部 1px 细分隔线。
    final toolbarH = subtitle != null ? 60.0 : (large ? 52.0 : kToolbarHeight);
    final effectiveOverlayStyle =
        systemOverlayStyle ??
        (backgroundColor == null
            ? null
            : systemUiOverlayStyleFor(
                ThemeData.estimateBrightnessForColor(backgroundColor!),
                navigationBarColor: backgroundColor,
              ));
    if (AppStyle.isClassic(context)) {
      return AppBar(
        centerTitle: centerTitle,
        toolbarHeight: toolbarH,
        backgroundColor: backgroundColor ?? t.background,
        foregroundColor: fg,
        systemOverlayStyle: effectiveOverlayStyle,
        elevation: 0,
        scrolledUnderElevation: 0,
        automaticallyImplyLeading: false,
        leading: effectiveLeading,
        leadingWidth: leadingWidth,
        titleSpacing: effectiveLeading == null ? AppSpacing.lg : 4,
        title: titleColumn,
        actions: actions.isEmpty
            ? null
            : [...actions, const SizedBox(width: AppSpacing.sm)],
        bottom: bordered
            ? PreferredSize(
                preferredSize: const Size.fromHeight(1),
                child: Container(height: 1, color: t.border),
              )
            : null,
      );
    }

    return AppBar(
      centerTitle: centerTitle,
      toolbarHeight: toolbarH,
      backgroundColor: backgroundColor ?? t.background,
      foregroundColor: fg,
      systemOverlayStyle: effectiveOverlayStyle,
      elevation: 0,
      scrolledUnderElevation: 0,
      automaticallyImplyLeading: false,
      leading: effectiveLeading,
      leadingWidth: leadingWidth,
      titleSpacing: effectiveLeading == null ? AppSpacing.lg : 4,
      title: titleColumn,
      actions: actions.isEmpty
          ? null
          : [...actions, const SizedBox(width: AppSpacing.sm)],
      bottom: bordered
          ? PreferredSize(
              preferredSize: const Size.fromHeight(1),
              child: Container(height: 1, color: t.border),
            )
          : null,
    );
  }
}
