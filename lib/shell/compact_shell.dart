import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../routes.dart';
import '../state/sessions_controller.dart';
import '../ui/floating_dock.dart';
import '../ui/icons.dart';
import '../ui/page.dart';
import '../ui/tokens.dart';
import 'page_tables.dart';
import 'shell_controller.dart';

/// 紧凑壳（手机 / 平板窄分屏）：三 tab 各持导航栈 + 悬浮 dock。
/// dock 仅根页显示、push 二级页隐藏、键盘弹起隐藏（§7.5）；
/// BottomBar 自身管理 body 底部留白与安全区。
class CompactShell extends StatefulWidget {
  const CompactShell({super.key});

  @override
  State<CompactShell> createState() => _CompactShellState();
}

class _CompactShellState extends State<CompactShell> {
  static final List<GetPage<dynamic>> _hostPages = hostTabPages();
  static final List<GetPage<dynamic>> _sessionPages = sessionTabPages();
  static final List<GetPage<dynamic>> _settingsPages = settingsTabPages();

  late final List<Widget> _navigators = [
    RepaintBoundary(
      child: _TabNavigator(
        navId: NavIds.hosts,
        initialRoute: Routes.hosts,
        pages: _hostPages,
      ),
    ),
    RepaintBoundary(
      child: _TabNavigator(
        navId: NavIds.sessions,
        initialRoute: Routes.sessions,
        pages: _sessionPages,
      ),
    ),
    RepaintBoundary(
      child: _TabNavigator(
        navId: NavIds.settings,
        initialRoute: Routes.settings,
        pages: _settingsPages,
      ),
    ),
  ];

  // 将 Tab 切换区与 Dock 状态（键盘高度 / 会话角标 / 显隐）完全解耦，
  // 避免键盘弹起逐帧动画或会话角标变更触发全页 IndexedStack 重建。
  late final Widget _tabStackBody = Obx(() {
    final tabIndex = Get.find<ShellController>().tab.value;
    return _TabBody(
      index: tabIndex,
      child: IndexedStack(
        index: tabIndex,
        children: [
          for (var i = 0; i < _navigators.length; i++)
            TickerMode(enabled: i == tabIndex, child: _navigators[i]),
        ],
      ),
    );
  });

  @override
  Widget build(BuildContext context) {
    final c = Get.find<ShellController>();
    final sessions = Get.find<SessionsController>();
    final keyboardUp = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Obx(() {
      final showDock = c.dockVisible && !keyboardUp;
      final activeSessions = sessions.activeCount;
      // FloatingDock = FlClash home shell：body 满铺、dock 叠放底缘，
      // 周边透明；resting 净空经 DockInsetScope 交给 tab 根页滚动 padding。
      return FloatingDock(
        visible: showDock,
        items: [
          FloatingDockItem(icon: AppIcons.server, label: 'dock.hosts'.tr),
          FloatingDockItem(
            icon: AppIcons.terminal,
            label: 'dock.sessions'.tr,
            badge: activeSessions,
          ),
          FloatingDockItem(icon: AppIcons.settings, label: 'dock.settings'.tr),
        ],
        index: c.tab.value,
        onTap: c.switchTab,
        body: _tabStackBody,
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
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: 1,
  );
  late final CurvedAnimation _curve = CurvedAnimation(
    parent: _controller,
    curve: AppMotion.curve,
  );
  double _direction = 1;
  late Animation<Offset> _slide = _buildSlide(1);

  Animation<Offset> _buildSlide(double dir) => Tween<Offset>(
    begin: Offset(dir * AppMotion.tabSlideFraction, 0),
    end: Offset.zero,
  ).animate(_curve);

  @override
  void didUpdateWidget(_TabBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index == widget.index) return;
    final nextDir = widget.index > oldWidget.index ? 1.0 : -1.0;
    if (nextDir != _direction) {
      _direction = nextDir;
      _slide = _buildSlide(nextDir);
    }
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
      position: _slide,
      child: FadeTransition(
        opacity: _curve,
        child: RepaintBoundary(child: widget.child),
      ),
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
              customTransition: AppCupertinoTransition.instance,
              transitionDuration: kAppPageTransitionDuration,
              popGesture: true,
            );
          }
        }
        return null;
      },
    );
  }
}
