import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:get/get.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'header.dart';
import 'style.dart';
import 'theme.dart';
import 'tokens.dart';

/// 嵌套路由推页时长（350ms 贴合原生 UIKit push，单曲线 Cupertino 缓动顺滑不急刹）。
const Duration kAppPageTransitionDuration = Duration(milliseconds: 350);

/// 原生单曲线 Cupertino 推页转场：绕开 GetX `Transition.cupertino` 先套一层
/// `CurvedAnimation(easeOutQuad)` 再传给 `CupertinoPageTransition` 二次套
/// `fastEaseInToSlowEaseOut` 的已知 bug（该二次缓动会让进页前 100ms 急刹、
/// 退页中段停顿，并与单曲线 `secondaryRouteAnimation` 严重不同步）。
class AppCupertinoTransition extends CustomTransition {
  AppCupertinoTransition();

  static final AppCupertinoTransition instance = AppCupertinoTransition();

  @override
  Widget buildTransition(
    BuildContext context,
    Curve? curve,
    Alignment? alignment,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final linearTransition =
        Navigator.maybeOf(context)?.userGestureInProgress ?? false;
    return CupertinoPageTransition(
      primaryRouteAnimation: animation,
      secondaryRouteAnimation: secondaryAnimation,
      linearTransition: linearTransition,
      child: child,
    );
  }
}

/// ui/AppPage：页面骨架（Classic Scaffold / Glass GlassScaffold）。
/// extendBody:false → body 排在页头之下、底栏之上（与原生 Scaffold 同布局，
/// 页面内容不被玻璃页头遮挡）；关闭 GlassScaffold edgeFade（extendBody:false 下
/// 内容本就不穿越页头，跳过全宽 18px 边缘模糊着色器以保障 120fps）。
class AppPage extends StatelessWidget {
  const AppPage({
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
    required this.body,
    this.floatingActionButton,
    this.bottomNavigationBar,
    this.backgroundColor,
    this.headerBackgroundColor,
    this.headerForegroundColor,
    this.safeBottom = true,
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
  final Widget body;
  final Widget? floatingActionButton;
  final Widget? bottomNavigationBar;
  final Color? backgroundColor;
  final Color? headerBackgroundColor;
  final Color? headerForegroundColor;
  final bool safeBottom;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final header = AppHeader(
      title: title,
      titleTrailing: titleTrailing,
      subtitle: subtitle,
      subtitleLeading: subtitleLeading,
      actions: actions,
      leading: leading,
      leadingWidth: leadingWidth,
      showBack: showBack,
      large: large,
      centerTitle: centerTitle,
      bordered: bordered,
      backgroundColor: headerBackgroundColor,
      foregroundColor: headerForegroundColor,
      onBack: onBack,
    );
    // HyperOS 体系：flutter_miuix 原版 MiuixScaffold + MiuixTopAppBar/MiuixSmallTopAppBar。
    // MiuixScaffold 内置 MiuixSurface、MiuixPopupScope/MiuixPopupHost 与原生 FAB 定位；
    // 底部叠合软键盘 viewInsets，保证表单页不遮挡输入。
    if (AppStyle.isMiuix(context)) {
      final imeBottom = MediaQuery.viewInsetsOf(context).bottom;
      return RepaintBoundary(
        child: MiuixThemeBridge(
          child: MiuixScaffold(
            containerColor: backgroundColor,
            topBar: header,
            bottomBar: bottomNavigationBar,
            floatingActionButton: floatingActionButton,
            content: (padding) => Material(
              type: MaterialType.transparency,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  padding.left,
                  padding.top,
                  padding.right,
                  math.max(safeBottom ? padding.bottom : 0, imeBottom),
                ),
                child: body,
              ),
            ),
          ),
        ),
      );
    }
    // 经典体系：M3 Scaffold + 实色页头；布局/安全区与玻璃体系一致。
    if (AppStyle.isClassic(context)) {
      return RepaintBoundary(
        child: Scaffold(
          backgroundColor: backgroundColor ?? t.background,
          appBar: header,
          bottomNavigationBar: bottomNavigationBar,
          floatingActionButton: floatingActionButton,
          body: SafeArea(top: false, bottom: safeBottom, child: body),
        ),
      );
    }
    final bgColor = backgroundColor ?? t.background;
    // 液态玻璃体系在标准页面背景上铺设极淡右上角环境径向光晕（visual-v2 .app-surface::before），
    // 单次静态绘制（RepaintBoundary 缓存纹理）零 BackdropFilter 开销，让页头按钮、Dock 与浮层有真实色彩深度。
    // 必须先以不透明 ColoredBox(color: bgColor) 打底再叠渐变：BoxDecoration 同时传 color 与
    // gradient 时 Paint.shader 会覆盖 Paint.color，导致页面背景退化为全透明、推页时透出底层页面残影。
    // 显式指定 backgroundColor（如终端深黑画布）时不叠加光晕。
    final Widget? ambientBg = backgroundColor != null
        ? null
        : RepaintBoundary(
            child: ColoredBox(
              color: bgColor,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0.72, -0.88),
                    radius: 1.05,
                    colors: t.isDark
                        ? const [
                            Color(0x2238BDF8),
                            Color(0x128B5CF6),
                            Color(0x00000000),
                          ]
                        : const [
                            Color(0x1C38BDF8),
                            Color(0x0E8B5CF6),
                            Color(0x00000000),
                          ],
                    stops: const [0.0, 0.42, 0.78],
                  ),
                ),
              ),
            ),
          );
    // 外层 RepaintBoundary 隔离 CupertinoPageTransition.DecoratedBoxTransition
    // 逐帧阴影动画引发的全页重绘；transitionCornerRadius: 0.0 关闭推页期间
    // GlassPageTransitionClip 的全屏抗锯齿超椭圆裁切与 MaskFilter.blur 阴影重绘。
    return RepaintBoundary(
      child: GlassScaffold(
        background: ambientBg,
        backgroundColor: backgroundColor ?? t.background,
        // 禁用无意义的全屏 toImageSync 纹理采样 ticker（纯色/静态背景无需逐帧拷屏）。
        enableBackgroundSampling: false,
        transitionCornerRadius: 0.0,
        extendBody: false,
        edgeFade: false,
        appBarHeight: header.preferredSize.height,
        appBar: header,
        bottomBar: bottomNavigationBar,
        // GlassScaffold 为 Cupertino 基座，无 Material 祖先；透明 Material 兜底
        // 供页面内残留 Material 控件（InkWell 等）正常工作，不改玻璃观感。
        body: Material(
          type: MaterialType.transparency,
          child: Stack(
            children: [
              SafeArea(top: false, bottom: safeBottom, child: body),
              if (floatingActionButton != null)
                Positioned(
                  right: AppSpacing.lg,
                  bottom: AppSpacing.lg,
                  child: SafeArea(
                    top: false,
                    bottom: safeBottom,
                    child: floatingActionButton!,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
