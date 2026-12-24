import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'list_item.dart';
import 'style.dart';
import 'tokens.dart';

/// 解析液态玻璃浮层托盘（底部弹层 / 弹窗 / 上下文菜单 / 认证卡 / 批量浮条）的 iOS 27 满磨砂光学：
/// 沿用全局 [GlassTheme] 的明暗边界与折射参数，但改用全幅高强度高斯模糊（`blur: 24`, `frost: 0`）
/// 与高不透明度磨砂体色（~84%），彻底消除 iOS 27 默认 `frostOpacity < 1`（浅色 0.73 / 深色 0.85）
/// 导致的背景锐利文字透叠，以及 `standard` / `frostStep` 下 `frost: 14` 退化为 `blur: 3.5` 的过透问题。
LiquidGlassSettings glassOverlaySettings(BuildContext context) {
  final isDark = GlassTheme.brightnessOf(context) == Brightness.dark;
  final themeSettings = GlassThemeData.of(context).settingsFor(context) ??
      (isDark ? GlassThemeSettings.ios27Dark : GlassThemeSettings.ios27Light);
  final resolved = themeSettings.applyTo(const LiquidGlassSettings());
  return resolved.copyWith(
    blur: 24.0,
    frost: 0.0,
    frostOpacity: 1.0,
    glassColor: isDark
        ? const Color(0xD6242428)
        : const Color(0xD6F8F8FA),
    saturation: isDark ? 1.3 : 1.5,
  );
}

/// 解析悬浮底栏（[FloatingDock] / `GlassTabBar.bottom`）的 iOS 27 磨砂玻璃光学：
/// 比全屏弹层略轻盈通透（~76% 磨砂体色 + `blur: 18`），既让滚动经过底栏的彩色图标透出柔和光晕，
/// 又彻底消除 `ios27Light/Dark` 默认 `frostOpacity < 1` 及降档 `blur: 3.5` 导致的底卡锐利文字穿叠；
/// 浅色下补足双层轻盈悬浮投影，确保胶囊轮廓在纯白卡片之上清晰分离。
LiquidGlassSettings glassDockSettings(BuildContext context) {
  final isDark = GlassTheme.brightnessOf(context) == Brightness.dark;
  final themeSettings = GlassThemeData.of(context).settingsFor(context) ??
      (isDark ? GlassThemeSettings.ios27Dark : GlassThemeSettings.ios27Light);
  final resolved = themeSettings.applyTo(const LiquidGlassSettings());
  return resolved.copyWith(
    blur: 18.0,
    frost: 0.0,
    frostOpacity: 1.0,
    glassColor: isDark
        ? const Color(0xC2222226)
        : const Color(0xC2F7F7FA),
    saturation: isDark ? 1.4 : 1.7,
    shadow: isDark
        ? const <BoxShadow>[]
        : const [
            BoxShadow(
              color: Color(0x16000000),
              blurRadius: 18,
              offset: Offset(0, 6),
            ),
            BoxShadow(
              color: Color(0x0D000000),
              blurRadius: 3,
              offset: Offset(0, 1),
            ),
          ],
  );
}

/// 解析静态背景（页头 / 页面底色 / 侧栏）上液态玻璃控件（按钮 / 搜索栏）的 iOS 27 光学：
/// 沿用全局 [GlassTheme] 的明暗设置（保留玻璃底色、高光边缘、半月吸收与浅色投影），
/// 将 `blur` 与 `frost` 归零以跳过全屏 BackdropFilter 拷屏与逐行磨砂，避免推页卡顿。
LiquidGlassSettings glassStaticControlSettings(
  BuildContext context, {
  Brightness? brightness,
}) {
  final effectiveBrightness = brightness ?? GlassTheme.brightnessOf(context);
  final isDark = effectiveBrightness == Brightness.dark;
  final themeData = GlassThemeData.of(context);
  final variant = isDark ? themeData.dark : themeData.light;
  final themeSettings = variant.settings ??
      (isDark ? GlassThemeSettings.ios27Dark : GlassThemeSettings.ios27Light);
  return themeSettings
      .applyTo(const LiquidGlassSettings())
      .copyWith(blur: 0, frost: 0);
}

/// 在液态玻璃体系下向自定义 V2 实色卡（主机行卡 / 会话卡 / 传输卡 / 表单卡 /
/// 同步卡 / 详情元信息表）发布 [GlassSurfaceStyle.solid]，避免列表卡片内的
/// [AppButton] / [AppIconButton] / [AppTextField] 逐行挂载实时玻璃着色器，
/// 既还原 iOS inset-grouped 实色卡内控件观感，又保障滚动 120fps。
class AppSolidScope extends StatelessWidget {
  const AppSolidScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!AppStyle.isGlass(context)) return child;
    return InheritedGlassSurfaceStyle(
      surfaceStyle: GlassSurfaceStyle.solid,
      child: child,
    );
  }
}

/// ui/Surface / Card：liquid glass 设计语言下的内容卡（§7.5）。
/// 内容卡用实色面（GlassContainer.card + solid）保证可读性——玻璃归导航/浮层，
/// 密集内容保实色（库设计指引 / iOS 26 inset-grouped）。[color] 非空时作 tint。
class AppSurface extends StatelessWidget {
  const AppSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.color,
    this.radius = AppRadius.md,
    this.bordered = true,
    this.clip = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final double radius;
  final bool bordered;
  final bool clip;

  @override
  Widget build(BuildContext context) {
    // HyperOS 体系：原版 MiuixCard（超椭圆圆角 + surfaceContainer 实色面，无描边无投影）。
    if (AppStyle.isMiuix(context)) {
      final mc = MiuixTheme.of(context).colors;
      final r = radius < MiuixCardDefaults.cornerRadius
          ? MiuixCardDefaults.cornerRadius
          : radius;
      return MiuixCard(
        cornerRadius: r,
        insideMargin: padding,
        colors: color == null
            ? null
            : MiuixCardColors(
                color: color!,
                contentColor: mc.onSurfaceContainer,
              ),
        child: child,
      );
    }
    final t = context.tokens;
    final r = radius < AppRadius.lg ? AppRadius.lg : radius;
    // 经典体系（V2 现代极简）：16 圆角实色卡 + 1px 描边 + 顶部微高光（浅色附轻柔陶瓷投影）。
    if (AppStyle.isClassic(context)) {
      final surface = Material(
        color: color ?? t.card,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(r),
          side: bordered ? BorderSide(color: t.cardBorder) : BorderSide.none,
        ),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: bordered
              ? BoxDecoration(border: Border(top: BorderSide(color: t.topGlow)))
              : const BoxDecoration(),
          child: Padding(padding: padding, child: child),
        ),
      );
      final shadows = t.cardShadow;
      if (shadows == null) return surface;
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(r),
          boxShadow: shadows,
        ),
        child: surface,
      );
    }
    return GlassContainer.card(
      surfaceStyle: GlassSurfaceStyle.solid,
      shape: LiquidRoundedSuperellipse(borderRadius: r),
      padding: padding,
      color: color,
      clipBehavior: clip ? Clip.antiAlias : Clip.none,
      child: child,
    );
  }
}

/// 设置页分组面：liquid glass 分组（§5.8），实色面 + 内缩分隔线（库默认）。
class AppGroup extends StatelessWidget {
  const AppGroup({super.key, required this.children, this.title});

  final List<Widget> children;
  final String? title;

  /// 库默认为带 leading 的行插入的分隔线缩进
  /// （32 leading 槽 + 12 间隔 + 12 内容内缩）。
  static const double _leadingDividerIndent = 56;

  /// GlassGroupedSection 只在子级直接是 [GlassListTile] 时识别 leading，
  /// 并按库默认缩进（有 leading=56、无 leading=16）插入分隔线。
  /// [AppListItem] 包了一层，库看不到 leading，这里按同一默认规则自行插入。
  List<Widget> _withDividers() {
    if (children.length < 2) return children;
    final out = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      final child = children[i];
      out.add(child);
      if (i == children.length - 1) continue;
      if (child is GlassDivider || children[i + 1] is GlassDivider) continue;
      final hasLeading = child is AppListItem && child.leading != null;
      out.add(
        GlassDivider(
          indent: hasLeading ? _leadingDividerIndent : AppSpacing.lg,
          endIndent: AppSpacing.lg,
        ),
      );
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    // HyperOS 体系：原版 MiuixSmallTitle + MiuixCard + MiuixHorizontalDivider（miuix 标准分组卡片）。
    if (AppStyle.isMiuix(context)) {
      final kids = <Widget>[];
      for (var i = 0; i < children.length; i++) {
        kids.add(children[i]);
        if (i == children.length - 1) continue;
        final hasLeading =
            children[i] is AppListItem &&
            (children[i] as AppListItem).leading != null;
        kids.add(
          Padding(
            padding: EdgeInsets.only(
              left: hasLeading ? _leadingDividerIndent : AppSpacing.lg,
              right: AppSpacing.lg,
            ),
            child: const MiuixHorizontalDivider(),
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null) MiuixSmallTitle(title!),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: MiuixCard(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: kids,
              ),
            ),
          ),
        ],
      );
    }
    // 经典体系（V2 现代极简）：16 圆角实色分组卡 + 轻细内分隔线 + 浅色陶瓷投影。
    if (AppStyle.isClassic(context)) {
      final t = context.tokens;
      final kids = <Widget>[];
      for (var i = 0; i < children.length; i++) {
        kids.add(children[i]);
        if (i == children.length - 1) continue;
        final hasLeading =
            children[i] is AppListItem &&
            (children[i] as AppListItem).leading != null;
        kids.add(
          Divider(
            height: 1,
            indent: hasLeading ? _leadingDividerIndent : AppSpacing.lg,
            endIndent: AppSpacing.lg,
            color: t.dividerHairline,
          ),
        );
      }
      final card = Material(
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
          child: Column(children: kids),
        ),
      );
      final shadows = t.cardShadow;
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: 6,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 7, top: 4),
                child: Text(
                  title!,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: t.mutedForeground,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            if (shadows != null)
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  boxShadow: shadows,
                ),
                child: card,
              )
            else
              card,
          ],
        ),
      );
    }
    // 分组内外距、分隔线缩进、标题字体全部用库默认：
    // margin 16/6（iOS inset-grouped）、header secondaryLabel 13。
    // 页面不再叠加横向 padding（否则双倍内缩）。
    return GlassGroupedSection(
      surfaceStyle: GlassSurfaceStyle.solid,
      header: title == null ? null : Text(title!),
      children: _withDividers(),
    );
  }
}
