import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:get/get.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'icon_button.dart';
import 'icons.dart';
import 'style.dart';
import 'surface.dart';
import 'theme.dart';
import 'tokens.dart';

/// ui/AppHeader：双体系页头（Classic 现代极简 / Glass 液态玻璃），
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
      crossAxisAlignment:
          centerTitle ? CrossAxisAlignment.center : CrossAxisAlignment.start,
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
        fontWeightAdjustment:
            (MediaQuery.maybeBoldTextOf(context) ?? false) ? 100 : 0,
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
                    : Column(mainAxisSize: MainAxisSize.min, children: bottomParts)),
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
    if (AppStyle.isClassic(context)) {
      return AppBar(
        centerTitle: centerTitle,
        toolbarHeight: toolbarH,
        backgroundColor: backgroundColor ?? t.background,
        foregroundColor: fg,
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

    // 玻璃体系：body 不滚到页头下方（extendBody:false），页头按钮背后是静态底色/环境光晕；
    // 1. surfaceStyle 设为 transparent 跳过全宽 scroll-under 高斯模糊；
    // 2. groupBackdrop: false + 局部 GlassTheme(standard) + buttonSettings(blur:0, frost:0)
    //    避免 GlassAppBar 默认 GlassIsolationScope(premium) 引发的推页首帧 toImageSync 阻塞、
    //    60+ 切片 FrostRows 与逐帧全屏 BackdropFilter 拷屏，同时保留 iOS 27 玻璃质感/高光/阴影。
    // 3. 显式指定不同明暗的页头底色（如浅色主题下的恒深终端页头）时同步覆写明暗。
    final currentBrightness = GlassTheme.brightnessOf(context);
    final headerBrightness = backgroundColor == null
        ? currentBrightness
        : (backgroundColor!.computeLuminance() < 0.5
              ? Brightness.dark
              : Brightness.light);
    final brightnessOverridden = headerBrightness != currentBrightness;
    final glassData = GlassTheme.maybeOf(context)?.data ?? buildGlassTheme();
    var barThemeData = glassData.copyWith(
      light: glassData.light.copyWith(quality: GlassQuality.standard),
      dark: glassData.dark.copyWith(quality: GlassQuality.standard),
    );
    if (brightnessOverridden) {
      barThemeData = barThemeData.copyWith(brightness: headerBrightness);
    }

    Widget bar = GlassAppBar(
      centerTitle: centerTitle,
      toolbarHeight: toolbarH,
      padding: EdgeInsets.symmetric(
        horizontal: effectiveLeading == null ? AppSpacing.lg : AppSpacing.md,
      ),
      surfaceStyle: GlassAppBarSurfaceStyle.transparent,
      groupBackdrop: false,
      buttonSettings: glassStaticControlSettings(
        context,
        brightness: headerBrightness,
      ),
      backgroundColor: backgroundColor ?? const Color(0x00000000),
      backdropTint: backgroundColor,
      leading: effectiveLeading,
      title: titleColumn,
      actions: actions,
      bottom: bordered
          ? PreferredSize(
              preferredSize: const Size.fromHeight(1),
              child: Container(
                height: 1,
                color: backgroundColor != null &&
                        backgroundColor!.computeLuminance() < 0.5
                    ? const Color(0x1AFFFFFF)
                    : t.dividerHairline,
              ),
            )
          : null,
    );

    if (brightnessOverridden) {
      bar = CupertinoTheme(
        data: CupertinoTheme.of(context).copyWith(
          brightness: headerBrightness,
        ),
        child: bar,
      );
    }
    return GlassTheme(data: barThemeData, child: bar);
  }
}
