import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/app.dart';
import 'package:winssh/db/database.dart';
import 'package:winssh/db/repositories.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/dart_engine.dart';
import 'package:winssh/routes.dart';
import 'package:winssh/shell/shell_controller.dart';
import 'package:winssh/state/settings_controller.dart';
import 'package:winssh/state/sessions_controller.dart';
import 'package:winssh/ui/button.dart';
import 'package:winssh/ui/field.dart';
import 'package:winssh/ui/floating_dock.dart';
import 'package:winssh/ui/list_item.dart';
import 'package:winssh/ui/style.dart';
import 'package:winssh/ui/tokens.dart';
import 'package:xterm/xterm.dart' hide TerminalController;

/// 壳层与核心连接流程（§4.1 / §5.3 / §7.5）：
/// 紧凑壳 dock 显隐联动、主机 → TOFU → 认证 → 终端全链路、常规壳侧栏。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DartEngineApi native;
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('widget_test_');
    native = DartEngineApi.forTest(dbPath: '${tempDir.path}/test.db');
    Engine.register(native);
    Get.testMode = true;
    // 本文件覆盖默认 Material UI 的壳层回归。
    SettingsController.visualStyle.value = VisualStyle.classic;

    await native.settings.set(SettingsController.kVisualStyle, 'classic');
    await native.hosts.create(
      const HostRow(
        id: '',
        name: 'Demo',
        user: 'deploy',
        hostname: 'demo.example.com',
      ),
    );
  });

  tearDown(() async {
    Get.reset();
    // Windows 下 sqlite 句柄可能仍占用临时库文件（OS error 32），
    // 清理作 best-effort，不影响断言结果。
    try {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    } on FileSystemException {
      // 忽略占用导致的删除失败。
    }
  });

  Future<void> pumpClassicApp(WidgetTester tester) async {
    SettingsController.visualStyle.value = VisualStyle.classic;
    await tester.pumpWidget(const WinSshApp());
    SettingsController.visualStyle.value = VisualStyle.classic;
    await tester.pump();
  }

  void useCompact(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('compact: connect flow hostkey → auth → ready, dock hides', (
    tester,
  ) async {
    useCompact(tester);
    await pumpClassicApp(tester);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    // 根页：主机列表 + 悬浮 dock。
    expect(find.text('Demo'), findsOneWidget);
    expect(find.byType(FloatingDock), findsOneWidget);
    final shell = Get.find<ShellController>();
    expect(shell.dockVisible, isTrue);

    // 点按主机 → 当前栈 push 终端页，dock 隐藏（§7.5）。
    await tester.tap(find.text('Demo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(shell.dockVisible, isFalse);

    // stub 400ms 后进入 hostkey：TOFU 对话框。
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('First connection to this server'), findsOneWidget);
    await tester.tap(find.widgetWithText(AppButton, 'Trust & continue'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // 无已存凭据 → 终端区域内联认证卡片（§5.3）。
    expect(find.text('Server requires authentication'), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byType(AppTextField),
        matching: find.byType(EditableText),
      ),
      'secret',
    );
    await tester.tap(find.widgetWithText(AppButton, 'Connect'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // ready：认证卡片消失，终端在位，头部状态 Connected。
    expect(find.text('Server requires authentication'), findsNothing);
    expect(find.byType(TerminalView), findsOneWidget);
    expect(find.textContaining('Connected'), findsOneWidget);

    // 返回只离页，dock 复现（会话全局存活，§4.3）。
    Get.back(id: NavIds.hosts);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(shell.dockVisible, isTrue);
    expect(Get.find<SessionsController>().entries, hasLength(1));
  });

  testWidgets('regular (≥600px): sidebar replaces dock', (tester) async {
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpClassicApp(tester);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byType(FloatingDock), findsNothing);
    expect(find.text('Sessions'), findsOneWidget);
    // 常规壳左侧主机栏与右侧舰队总览均展示主机。
    expect(find.text('Demo'), findsAtLeastNWidgets(1));
    expect(Get.find<ShellController>().regular, isTrue);
  });

  testWidgets('regular: sidebar collapse toggle rails to 48 and persists', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpClassicApp(tester);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    final sidebar = find.byKey(const ValueKey('regular-sidebar'));
    expect(tester.getSize(sidebar).width, 320);

    // 收起：250ms 宽度过渡到 48 rail，落库 app.sidebar_collapsed=1。
    await tester.tap(find.byTooltip('Collapse sidebar'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(tester.getSize(sidebar).width, 48);
    expect(
      await native.settings.get(SettingsController.kSidebarCollapsed),
      '1',
    );

    // 展开：回 320，落库 0。
    await tester.tap(find.byTooltip('Expand sidebar'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(tester.getSize(sidebar).width, 320);
    expect(
      await native.settings.get(SettingsController.kSidebarCollapsed),
      '0',
    );
  });

  testWidgets('compact: host list shows group header and protocol chips', (
    tester,
  ) async {
    useCompact(tester);
    await pumpClassicApp(tester);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    // 分组头（host_groups）+ 全部筛选片计数 + 默认展开的组内主机。
    expect(find.text('Default'), findsOneWidget);
    expect(find.text('All 1'), findsOneWidget);
    expect(find.text('Demo'), findsOneWidget);

    // 点分组头收起：组内主机隐藏（高度过渡动画结束后不可见），计数仍在。
    await tester.tap(find.text('Default'));
    await tester.pumpAndSettle();
    expect(find.text('Demo'), findsNothing);
    expect(find.text('All 1'), findsOneWidget);

    // 再点展开：主机回来。
    await tester.tap(find.text('Default'));
    await tester.pumpAndSettle();
    expect(find.text('Demo'), findsOneWidget);
  });

  testWidgets('compact: kind tile, desktop-only badge, protocol filter', (
    tester,
  ) async {
    await native.hosts.create(
      const HostRow(
        id: '',
        name: 'WinBox',
        user: 'admin',
        hostname: 'rdp.example.com',
        kind: 'rdp',
      ),
    );
    useCompact(tester);
    await pumpClassicApp(tester);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    // 非移动端支持的桌面协议仍展示（分类浏览），但标「桌面端专用」。
    expect(find.text('All 2'), findsOneWidget);
    expect(find.text('WinBox'), findsOneWidget);
    expect(find.text('Desktop only'), findsOneWidget);

    // 点 RDP 筛选片：只剩 RDP 主机；切回全部恢复。
    await tester.tap(find.text('RDP').first);
    await tester.pump();
    expect(find.text('Demo'), findsNothing);
    expect(find.text('WinBox'), findsOneWidget);
    // “全部”计数只看搜索词，切协议时保持 2。
    await tester.tap(find.text('All 2'));
    await tester.pump();
    expect(find.text('Demo'), findsOneWidget);
  });

  // 组头吸顶（§5.1）：组内滚动时组头固定在列表顶端，下一组到达时接管。
  testWidgets('compact: group headers stick to top and hand off to next group', (
    tester,
  ) async {
    // 两个分组、足量主机：首组滚出后第二组仍能撑满视口，验证吸顶接管。
    final db = DatabaseService.openOnDisk('${tempDir.path}/test.db');
    final secondId = HostGroupRepository(db.db).insert('Second', sortOrder: 1);
    db.close();
    for (var i = 0; i < 20; i++) {
      await native.hosts.create(
        HostRow(
          id: 'prod-$i',
          name: 'Prod ${i.toString().padLeft(2, '0')}',
          user: 'u',
          hostname: 'prod$i.example.com',
        ),
      );
    }
    for (var i = 0; i < 15; i++) {
      await native.hosts.create(
        HostRow(
          id: 'stg-$i',
          groupId: secondId,
          name: 'Stg ${i.toString().padLeft(2, '0')}',
          user: 'u',
          hostname: 'stg$i.example.com',
        ),
      );
    }

    useCompact(tester);
    await pumpClassicApp(tester);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    final list = find.byType(CustomScrollView);
    final pinnedY = tester.getTopLeft(find.text('Default')).dy;

    // 上滚 300：首行滚出，首组组头仍停在列表顶端（吸顶）。
    await tester.drag(list, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('Demo'), findsNothing);
    expect(find.text('Default'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Default')).dy,
      moreOrLessEquals(pinnedY),
    );
    // 吸顶组头外层必须使用不透明画布底色遮挡下方滚过的主机行，防止顶圆角露直角。
    final pinnedHeaderBg = tester.widget<ColoredBox>(
      find
          .ancestor(of: find.text('Default'), matching: find.byType(ColoredBox))
          .first,
    );
    expect(pinnedHeaderBg.color, AppTokens.classicLight.background);

    // 滚到第二组：首组组头随组滚出，第二组组头接管吸顶位置。
    await tester.drag(list, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.text('Default'), findsNothing);
    expect(find.text('Second'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Second')).dy,
      moreOrLessEquals(pinnedY),
    );
    expect(find.text('Stg 14'), findsOneWidget);
  });

  // dock 切换动效（§7.5）由 AppDockBar 内建，
  // 壳层负责内容方向性淡入；此处断言配置契约 + 内容淡入时序 + reduceMotion 直切。
  group('dock switch motion', () {
    Finder contentFadeFinder() => find.ancestor(
      of: find.byType(IndexedStack),
      matching: find.byType(FadeTransition),
    );
    // dock 标签只在 AppDockBar 内取（body 页面标题可能同名，需排除）。
    Finder dockLabel(String text) => find.descendant(
      of: find.byType(AppDockBar),
      matching: find.text(text),
    ).first;

    testWidgets('default dock wired; content fades in', (tester) async {
      useCompact(tester);
      await pumpClassicApp(tester);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));

      // 配置契约（§7.5）：AppDockBar.bottom，指示器色交库默认
      // （未注入 → null，库内解析为 CupertinoTheme.primaryColor 系统蓝）。
      final bar = tester.widget<AppDockBar>(find.byType(AppDockBar));
      expect(bar.items, hasLength(3));
      expect(bar.index, 0);
      expect(dockLabel('Settings'), findsOneWidget);

      // 点按「设置」→ 动画中途：内容半透明（方向性淡入）。
      await tester.tap(dockLabel('Settings'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final midOpacity = tester
          .widget<FadeTransition>(contentFadeFinder())
          .opacity
          .value;
      expect(midOpacity, greaterThan(0));
      expect(midOpacity, lessThan(1));

      // 收尾：内容不透明、设置根页在位（页面标题 + dock 标签）。
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.widget<FadeTransition>(contentFadeFinder()).opacity.value,
        1,
      );
      expect(Get.find<ShellController>().tab.value, 2);
      // 页面标题 ×1 + 选中 dock 标签 ×2（AppDockBar 选中态 blend 双挂载）。
      expect(find.text('Settings'), findsNWidgets(3));
      expect(find.text('Demo'), findsNothing); // 主机页已 offstage
    });

    testWidgets('reduceMotion: switch is instant', (tester) async {
      useCompact(tester);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await pumpClassicApp(tester);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));

      // 直切：一帧到位，内容无中间态。
      await tester.tap(dockLabel('Settings'));
      await tester.pump();
      expect(
        tester.widget<FadeTransition>(contentFadeFinder()).opacity.value,
        1,
      );
      expect(Get.find<ShellController>().tab.value, 2);

      await tester.tap(dockLabel('Hosts'));
      await tester.pump();
      expect(
        tester.widget<FadeTransition>(contentFadeFinder()).opacity.value,
        1,
      );
      expect(Get.find<ShellController>().tab.value, 0);
    });
  });

  // 返回回归：页面在嵌套导航栈内，默认返回/保存后 pop 必须作用于
  // 页面所在的最近 Navigator（Get.back() 默认根栈会落空）。
  testWidgets('compact: host edit back button pops nested stack', (
    tester,
  ) async {
    useCompact(tester);
    await pumpClassicApp(tester);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    // 「+」push 新建主机到当前 tab 栈。
    await tester.tap(find.byTooltip('Add host'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('New host'), findsOneWidget);
    expect(Get.find<ShellController>().dockVisible, isFalse);

    // 点返回 → 回主机根页，dock 复现。
    await tester.tap(find.byTooltip('Back'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('New host'), findsNothing);
    expect(find.text('Demo'), findsOneWidget);
    expect(Get.find<ShellController>().dockVisible, isTrue);
  });

  testWidgets('compact: saving new host pops back to list', (tester) async {
    useCompact(tester);
    await pumpClassicApp(tester);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(find.byTooltip('Add host'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    Future<void> fill(String hint, String value) async {
      await tester.enterText(
        find.descendant(
          of: find.widgetWithText(AppTextField, hint),
          matching: find.byType(EditableText),
        ),
        value,
      );
    }

    await fill('prod-web-01', 'web-01');
    await fill('10.0.0.8 or example.com', '10.0.0.8');
    await fill('root', 'deploy');
    await tester.tap(find.widgetWithText(AppButton, 'Save'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // 保存后自动离页，新主机出现在列表。
    expect(find.text('New host'), findsNothing);
    expect(find.text('web-01'), findsOneWidget);
    expect(Get.find<ShellController>().dockVisible, isTrue);

    // 让保存 Toast（2200ms + 退场动画）播完，避免残留 Timer。
    await tester.pump(const Duration(milliseconds: 2200));
    await tester.pump(const Duration(milliseconds: 300));
  });

  // 认证失败反馈回归：失败到达时 state 不变（auth→auth），_StateOverlay
  // 须独立订阅挑战值才会重建渲染「Last failure」（M0 认证走查发现的 bug）。
  testWidgets('compact: wrong password shows failure feedback then retries', (
    tester,
  ) async {
    useCompact(tester);
    await pumpClassicApp(tester);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(find.text('Demo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.widgetWithText(AppButton, 'Trust & continue'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Server requires authentication'), findsOneWidget);

    // 空口令 → stub 判失败 → 卡片须即时渲染失败文案（state 仍 auth）。
    await tester.tap(find.widgetWithText(AppButton, 'Connect'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('Last failure:'), findsOneWidget);
    expect(find.text('Server requires authentication'), findsOneWidget);

    // 正确口令 → ready。
    await tester.enterText(
      find.descendant(
        of: find.byType(AppTextField),
        matching: find.byType(EditableText),
      ),
      'secret',
    );
    await tester.tap(find.widgetWithText(AppButton, 'Connect'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('Connected'), findsOneWidget);
  });

  // 设置页分组（§5.8）：行高/内边距/分隔线缩进走库默认。回归 AppListItem
  // 曾横向-only 覆盖 contentPadding，导致行无纵向内边距、文本溢出分组卡面。
  testWidgets('compact: settings rows keep AppListItem library defaults', (
    tester,
  ) async {
    useCompact(tester);
    await pumpClassicApp(tester);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(
      find.descendant(
        of: find.byType(AppDockBar),
        matching: find.text('Settings'),
      ).first,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final tileFinder = find.byType(AppListItem).first;
    // 20pt 图标行 + 上下各 12pt（库默认）→ 行高 44；旧实现纵向 0 时仅 20。
    expect(tester.getSize(tileFinder).height, greaterThanOrEqualTo(44));

    // 带 leading 的行之后，分隔线按库默认缩进到文字起点（56）。
    final dividers = tester.widgetList<Divider>(find.byType(Divider));
    expect(dividers.any((d) => d.indent == 56), isTrue);
    expect(tester.takeException(), isNull);
  });
}
