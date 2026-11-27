import 'package:flutter/material.dart';

import 'header.dart';
import 'tokens.dart';

/// ui/AppPage：页面骨架（页头 + 安全区 body）。
/// dock  clearance 由壳层经 MediaQuery.padding 注入，SafeArea 自动消费。
class AppPage extends StatelessWidget {
  const AppPage({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    this.showBack = false,
    this.large = false,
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
  final String? subtitle;
  final List<Widget> actions;
  final bool showBack;
  final bool large;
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
    return Scaffold(
      backgroundColor: backgroundColor ?? t.background,
      appBar: AppHeader(
        title: title,
        subtitle: subtitle,
        actions: actions,
        showBack: showBack,
        large: large,
        backgroundColor: headerBackgroundColor,
        foregroundColor: headerForegroundColor,
        onBack: onBack,
      ),
      body: SafeArea(top: false, bottom: safeBottom, child: body),
      floatingActionButton: floatingActionButton,
      bottomNavigationBar: bottomNavigationBar,
    );
  }
}