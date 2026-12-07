import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'header.dart';
import 'style.dart';
import 'tokens.dart';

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
    // 经典体系：M3 Scaffold + 实色页头；布局/安全区与玻璃体系一致。
    if (AppStyle.isClassic(context)) {
      return Scaffold(
        backgroundColor: backgroundColor ?? t.background,
        appBar: header,
        bottomNavigationBar: bottomNavigationBar,
        floatingActionButton: floatingActionButton,
        body: SafeArea(top: false, bottom: safeBottom, child: body),
      );
    }
    return GlassScaffold(
      backgroundColor: backgroundColor ?? t.background,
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
                child: floatingActionButton!,
              ),
          ],
        ),
      ),
    );
  }
}
