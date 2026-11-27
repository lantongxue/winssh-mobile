import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../routes.dart';
import '../ui/floating_dock.dart';
import '../ui/icons.dart';
import '../ui/tokens.dart';
import 'page_tables.dart';
import 'shell_controller.dart';

/// 紧凑壳（手机 / 平板窄分屏）：三 tab 各持导航栈 + 悬浮圆角 dock。
/// dock 仅根页显示、push 二级页隐藏、键盘弹起隐藏（§7.5）；
/// 内容底部留白经 MediaQuery.padding 注入，SafeArea 自动消费。
class CompactShell extends StatelessWidget {
  const CompactShell({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Get.find<ShellController>();
    final mq = MediaQuery.of(context);
    return Obx(() {
      final keyboardUp = MediaQuery.viewInsetsOf(context).bottom > 0;
      final showDock = c.dockVisible && !keyboardUp;
      final clearance = showDock ? 64.0 + 10.0 : 0.0;
      return Scaffold(
        backgroundColor: context.tokens.background,
        body: Stack(
          children: [
            MediaQuery(
              data: mq.copyWith(
                padding: mq.padding.copyWith(
                  bottom: mq.padding.bottom + clearance,
                ),
              ),
              child: _TabBody(
                index: c.tab.value,
                child: IndexedStack(
                  index: c.tab.value,
                  children: [
                    _TabNavigator(
                      navId: NavIds.hosts,
                      initialRoute: Routes.hosts,
                      pages: hostTabPages(),
                    ),
                    _TabNavigator(
                      navId: NavIds.sessions,
                      initialRoute: Routes.sessions,
                      pages: sessionTabPages(),
                    ),
                    _TabNavigator(
                      navId: NavIds.settings,
                      initialRoute: Routes.settings,
                      pages: settingsTabPages(),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 20,
              right: 20,
              bottom: mq.padding.bottom + 10,
              child: AnimatedOpacity(
                opacity: showDock ? 1 : 0,
                duration: AppMotion.of(context, AppMotion.fast),
                child: IgnorePointer(
                  ignoring: !showDock,
                  child: FloatingDock(
                    items: [
                      FloatingDockItem(
                        icon: AppIcons.server,
                        label: 'dock.hosts'.tr,
                      ),
                      FloatingDockItem(
                        icon: AppIcons.terminal,
                        label: 'dock.sessions'.tr,
                      ),
                      FloatingDockItem(
                        icon: AppIcons.settings,
                        label: 'dock.settings'.tr,
                      ),
                    ],
                    index: c.tab.value,
                    onTap: c.switchTab,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    });
  }
}

/// tab 切换动效（§7.3）：新内容从目标方向淡入 + 轻微平移（200ms）。
/// IndexedStack 原样保留各 tab 导航栈与页面状态（终端会话不中断）；
/// reduceMotion 时直切。dock 本体不参与平移（持久 chrome）。
class _TabBody extends StatefulWidget {
  const _TabBody({required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  State<_TabBody> createState() => _TabBodyState();
}

class _TabBodyState extends State<_TabBody>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, value: 1);
  late final CurvedAnimation _curve =
      CurvedAnimation(parent: _controller, curve: AppMotion.curve);
  double _direction = 1;

  @override
  void didUpdateWidget(_TabBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index == widget.index) return;
    _direction = widget.index > oldWidget.index ? 1 : -1;
    final duration = AppMotion.of(context, AppMotion.normal);
    if (duration == Duration.zero) {
      _controller.value = 1;
    } else {
      _controller
        ..duration = duration
        ..forward(from: 0);
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SlideTransition(
      position: Tween<Offset>(
        begin: Offset(_direction * AppMotion.tabSlideFraction, 0),
        end: Offset.zero,
      ).animate(_curve),
      child: FadeTransition(opacity: _curve, child: widget.child),
    );
  }
}

class _TabNavigator extends StatelessWidget {
  const _TabNavigator({
    required this.navId,
    required this.initialRoute,
    required this.pages,
  });

  final int navId;
  final String initialRoute;
  final List<GetPage> pages;

  @override
  Widget build(BuildContext context) {
    return Navigator(
      key: Get.nestedKey(navId),
      initialRoute: initialRoute,
      observers: [
        // GetObserver：嵌套栈同步 Get.routing/arguments 与路由级 DI 回收。
        GetObserver(null, Get.routing),
        Get.find<ShellController>().observerFor(navId),
      ],
      onGenerateRoute: (settings) {
        for (final page in pages) {
          if (page.name == settings.name) {
            return GetPageRoute(
              settings: settings,
              page: page.page,
              binding: page.binding,
              transition: Transition.cupertino,
              popGesture: true,
            );
          }
        }
        return null;
      },
    );
  }
}