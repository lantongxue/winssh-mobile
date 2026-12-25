import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:forui/forui.dart';
import 'package:get/get.dart';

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

/// ui/AppPage：页面骨架（Material Scaffold / MiuixScaffold）。
/// extendBody:false → body 排在页头之下、底栏之上（与原生 Scaffold 同布局，
/// 页面内容不被页头遮挡，页面主体保持实色背景。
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
    final overlayBrightness = headerBackgroundColor == null
        ? Theme.of(context).brightness
        : ThemeData.estimateBrightnessForColor(headerBackgroundColor!);
    final overlayStyle = systemUiOverlayStyleFor(
      overlayBrightness,
      navigationBarColor: backgroundColor ?? t.background,
    );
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
      systemOverlayStyle: overlayStyle,
      onBack: onBack,
    );
    // Forui 体系：原版 FScaffold + FHeader / FHeader.nested。
    // FScaffold 自带 FSheets、状态栏反色、resizeToAvoidBottomInset 与底栏布局；
    // body 包透明 Material 兼容业务页中的 InkWell / Tooltip 等子树。
    if (AppStyle.isForui(context)) {
      final content = Material(
        type: MaterialType.transparency,
        child: SafeArea(
          top: false,
          bottom: safeBottom && bottomNavigationBar == null,
          child: floatingActionButton == null
              ? body
              : Stack(
                  children: [
                    Positioned.fill(child: body),
                    PositionedDirectional(
                      end: 16,
                      bottom: 16,
                      child: floatingActionButton!,
                    ),
                  ],
                ),
        ),
      );
      return RepaintBoundary(
        child: ForuiThemeBridge(
          child: FScaffold(
            childPad: false,
            scaffoldStyle:
                backgroundColor == null && headerBackgroundColor == null
                ? const FScaffoldStyleDelta.context()
                : FScaffoldStyleDelta.delta(
                    backgroundColor: backgroundColor,
                    systemOverlayStyle: overlayStyle,
                  ),
            header: header,
            footer: bottomNavigationBar,
            child: content,
          ),
        ),
      );
    }
    // HyperOS 体系：flutter_miuix 原版 MiuixScaffold + MiuixTopAppBar/MiuixSmallTopAppBar。
    // MiuixScaffold 内置 MiuixSurface、MiuixPopupScope/MiuixPopupHost 与原生 FAB 定位，
    // 但不带 AnnotatedRegion；由外层显式声明状态栏与导航栏样式，确保从终端等深色页返回后即时复位。
    // 底部叠合软键盘 viewInsets，保证表单页不遮挡输入。
    if (AppStyle.isMiuix(context)) {
      final imeBottom = MediaQuery.viewInsetsOf(context).bottom;
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlayStyle,
        child: RepaintBoundary(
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
        ),
      );
    }
    // 经典体系：M3 Scaffold + 实色页头；布局/安全区与 Miuix 体系一致。
    if (AppStyle.isClassic(context)) {
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlayStyle,
        child: RepaintBoundary(
          child: Scaffold(
            backgroundColor: backgroundColor ?? t.background,
            appBar: header,
            bottomNavigationBar: bottomNavigationBar,
            floatingActionButton: floatingActionButton,
            body: SafeArea(top: false, bottom: safeBottom, child: body),
          ),
        ),
      );
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: RepaintBoundary(
        child: Scaffold(
          backgroundColor: backgroundColor ?? t.background,
          appBar: header,
          bottomNavigationBar: bottomNavigationBar,
          floatingActionButton: floatingActionButton,
          body: SafeArea(top: false, bottom: safeBottom, child: body),
        ),
      ),
    );
  }
}
