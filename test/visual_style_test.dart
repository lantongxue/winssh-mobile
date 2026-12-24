import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/app.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/dart_engine.dart';
import 'package:winssh/features/hosts/group_picker_sheet.dart';
import 'package:winssh/shell/shell_controller.dart';
import 'package:winssh/state/settings_controller.dart';
import 'package:winssh/ui/badge.dart';
import 'package:winssh/ui/breadcrumb.dart';
import 'package:winssh/ui/button.dart';
import 'package:winssh/ui/chip.dart';
import 'package:winssh/ui/dialog.dart';
import 'package:winssh/ui/feedback.dart';
import 'package:winssh/ui/field.dart';
import 'package:winssh/ui/floating_dock.dart';
import 'package:winssh/ui/icon_button.dart';
import 'package:winssh/ui/icons.dart';
import 'package:winssh/ui/list_item.dart';
import 'package:winssh/ui/page.dart';
import 'package:winssh/ui/segmented.dart';
import 'package:winssh/ui/sheet.dart';
import 'package:winssh/ui/sidebar_item.dart';
import 'package:winssh/ui/slider.dart';
import 'package:winssh/ui/style.dart';
import 'package:winssh/ui/surface.dart';
import 'package:winssh/ui/theme.dart';
import 'package:winssh/ui/toast.dart';
import 'package:winssh/ui/toggle.dart';
import 'package:winssh/ui/tokens.dart';

/// Material / Miuix / Forui 三套视觉体系的回归测试。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DartEngineApi native;
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('visual_style_test_');
    native = DartEngineApi.forTest(dbPath: '${tempDir.path}/test.db');
    Engine.register(native);
    Get.testMode = true;
    SettingsController.visualStyle.value = VisualStyle.miuix;
  });

  tearDown(() async {
    SettingsController.visualStyle.value = VisualStyle.miuix;
    Get.reset();
    try {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows 句柄占用，best-effort 清理。
    }
  });

  void useCompact(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('默认使用 Miuix UI，dock 与经典体系共用样式', (tester) async {
    useCompact(tester);
    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 400));

    expect(SettingsController.visualStyle.value, VisualStyle.miuix);
    expect(find.byType(FloatingDock), findsOneWidget);
    expect(find.byType(AppDockBar), findsOneWidget);
    expect(find.byType(MiuixFloatingNavigationBar), findsNothing);
  });

  testWidgets('经典组件使用 Material 内核', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light, style: VisualStyle.classic),
        home: Scaffold(
          body: ListView(
            children: [
              AppSwitch(value: true, onChanged: (_) {}),
              AppButton(label: '连接', onPressed: () {}),
              AppGroup(
                children: [
                  AppListItem(title: '行一', onTap: () {}),
                  AppListItem(title: '行二', onTap: () {}),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.byType(Switch), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.byType(ListTile), findsNWidgets(2));
  });

  testWidgets('切换到默认 Material 即时生效并持久化', (tester) async {
    useCompact(tester);
    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 400));

    Get.find<SettingsController>().setVisualStyle(VisualStyle.classic);
    await tester.pump(const Duration(milliseconds: 400));

    expect(SettingsController.visualStyle.value, VisualStyle.classic);
    expect(await native.settings.get(SettingsController.kVisualStyle), 'classic');
  });

  testWidgets('Miuix 主题可独立构建', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light, style: VisualStyle.miuix),
        home: const Scaffold(body: Text('Miuix')),
      ),
    );
    expect(find.text('Miuix'), findsOneWidget);
  });

  testWidgets('默认 dock 维护项目和选中项', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.dark),
        home: Scaffold(
          body: AppDockBar(
            items: const [
              FloatingDockItem(icon: AppIcons.server, label: '主机'),
              FloatingDockItem(icon: AppIcons.terminal, label: '会话'),
              FloatingDockItem(icon: AppIcons.settings, label: '设置'),
            ],
            index: 1,
            onTap: _noop,
          ),
        ),
      ),
    );
    expect(tester.widget<AppDockBar>(find.byType(AppDockBar)).index, 1);
    expect(find.text('会话').first, findsOneWidget);
  });

  test('Forui token 与 forui 原版 FColors.neutralLight / neutralDark 逐位对齐', () {
    final light = AppTokens.forStyle(VisualStyle.forui, Brightness.light);
    final dark = AppTokens.forStyle(VisualStyle.forui, Brightness.dark);

    expect(light.isForui, isTrue);
    expect(dark.isForui, isTrue);
    expect(light.background, FColors.neutralLight.background);
    expect(light.foreground, FColors.neutralLight.foreground);
    expect(light.card, FColors.neutralLight.card);
    expect(light.primary, FColors.neutralLight.primary);
    expect(light.primaryForeground, FColors.neutralLight.primaryForeground);
    expect(light.secondary, FColors.neutralLight.secondary);
    expect(light.muted, FColors.neutralLight.muted);
    expect(light.mutedForeground, FColors.neutralLight.mutedForeground);
    expect(light.destructive, FColors.neutralLight.destructive);
    expect(light.border, FColors.neutralLight.border);
    expect(light.scrim, FColors.neutralLight.barrier);
    expect(light.primaryButtonShadow, isEmpty);

    expect(dark.background, FColors.neutralDark.background);
    expect(dark.foreground, FColors.neutralDark.foreground);
    expect(dark.card, FColors.neutralDark.card);
    expect(dark.primary, FColors.neutralDark.primary);
    expect(dark.primaryForeground, FColors.neutralDark.primaryForeground);
    expect(dark.secondary, FColors.neutralDark.secondary);
    expect(dark.muted, FColors.neutralDark.muted);
    expect(dark.mutedForeground, FColors.neutralDark.mutedForeground);
    expect(dark.destructive, FColors.neutralDark.destructive);
    expect(dark.border, FColors.neutralDark.border);
    expect(dark.scrim, FColors.neutralDark.barrier);
    expect(dark.primaryButtonShadow, isEmpty);
  });

  testWidgets('Forui 组件使用 forui 原生内核（深浅双外观零异常）', (tester) async {
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(brightness, style: VisualStyle.forui),
          localizationsDelegates: const [FLocalizations.delegate],
          home: AppPage(
            title: 'Forui 示例',
            large: true,
            actions: [
              AppIconButton(icon: AppIcons.plus, primary: true, onPressed: () {}),
            ],
            body: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppSwitch(value: true, onChanged: (_) {}),
                  AppCheckbox(value: true, onChanged: (_) {}),
                  AppButton(label: '连接', onPressed: () {}),
                  AppSlider(value: 14, min: 10, max: 20, onChanged: (_) {}),
                  const AppTextField(label: '主机', hint: '10.0.0.1'),
                  const AppBadge(label: 'SSH', tone: AppBadgeTone.primary),
                  AppFilterChip(
                    label: '全部',
                    count: '3',
                    selected: true,
                    onTap: () {},
                  ),
                  AppSegmentedControl<String>(
                    value: 'a',
                    segments: const [
                      AppSegment(value: 'a', label: '密码'),
                      AppSegment(value: 'b', label: '私钥'),
                    ],
                    onChanged: (_) {},
                  ),
                  AppBreadcrumb(segments: const ['etc', 'ssh'], onTap: (_) {}),
                  const AppProgress(value: 0.5),
                  const AppSpinner(),
                  const AppSkeleton(height: 16),
                  const AppEmpty(icon: AppIcons.server, title: '空'),
                  SidebarItem(
                    icon: AppIcons.server,
                    label: '主机',
                    selected: true,
                    onTap: () {},
                  ),
                  SidebarItem(
                    icon: AppIcons.settings,
                    label: '设置',
                    centered: true,
                    onTap: () {},
                  ),
                  AppGroup(
                    title: '分组',
                    children: [
                      AppListItem(title: '行一', subtitle: '说明', onTap: () {}),
                      AppListItem(title: '行二', selected: true, onTap: () {}),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.byType(FScaffold), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w is FHeader), findsOneWidget);
      expect(find.byType(FSwitch), findsOneWidget);
      expect(find.byType(FCheckbox), findsOneWidget);
      expect(find.byType(FButton), findsAtLeastNWidgets(3));
      expect(find.byType(FSlider), findsOneWidget);
      expect(find.byType(FTextField), findsOneWidget);
      expect(find.byType(FBadge), findsOneWidget);
      expect(find.byType(FTabs), findsOneWidget);
      expect(find.byType(FBreadcrumb), findsOneWidget);
      expect(find.byType(FDeterminateProgress), findsOneWidget);
      expect(find.byType(FCircularProgress), findsOneWidget);
      expect(find.byType(FSidebarItem), findsOneWidget);
      expect(find.byType(FCard), findsOneWidget);
      expect(find.byType(FItem), findsNWidgets(2));
      expect(find.byType(FDivider), findsOneWidget);
    }
  });

  testWidgets('切换到 Forui 即时生效、挂载原版 FBottomNavigationBar/FToaster 并持久化恢复', (
    tester,
  ) async {
    useCompact(tester);
    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 400));

    final settings = Get.find<SettingsController>();
    settings.setVisualStyle(VisualStyle.forui);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(tester.takeException(), isNull);
    expect(SettingsController.visualStyle.value, VisualStyle.forui);
    expect(await native.settings.get(SettingsController.kVisualStyle), 'forui');
    expect(find.byType(FBottomNavigationBar), findsOneWidget);
    expect(find.byType(AppForuiToastHost), findsOneWidget);

    // 验证重启重新 load() 可正确恢复 forui，而非被重置回 miuix。
    SettingsController.visualStyle.value = VisualStyle.miuix;
    await settings.load();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(SettingsController.visualStyle.value, VisualStyle.forui);

    // 触发 Forui 原生 Toast，零异常渲染。
    AppToast.success('Forui 已启用');
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(find.byType(FToast), findsOneWidget);
    // 等 Toast 自动关闭，确保不残留未完成定时器。
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('Forui 对话框与自适应 Sheet（紧凑 + 平板）零异常渲染与关闭', (tester) async {
    for (final size in [const Size(390, 844), const Size(900, 720)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light, style: VisualStyle.forui),
          localizationsDelegates: const [FLocalizations.delegate],
          builder: (context, child) => ForuiThemeBridge(child: child!),
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  AppButton(
                    label: '开弹窗',
                    onPressed: () => showAppConfirm(
                      context,
                      title: '确认删除',
                      message: '此操作不可撤销',
                      confirmLabel: '删除',
                      destructive: true,
                    ),
                  ),
                  AppButton(
                    label: '开弹层',
                    onPressed: () => showAppSheet<void>(
                      context,
                      title: '选择项',
                      child: const Text('弹层正文'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('开弹窗'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(FDialog), findsOneWidget);
      expect(find.text('确认删除'), findsOneWidget);
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(find.byType(FDialog), findsNothing);

      await tester.tap(find.text('开弹层'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('选择项'), findsOneWidget);
      expect(find.text('弹层正文'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('弹层正文'), findsNothing);
    }
  });

  testWidgets('Forui 端到端业务页：Hosts / Settings / HostEdit / GroupPicker / Tablet Rail 零异常', (
    tester,
  ) async {
    final prod = await native.hosts.createGroup('Production');
    await native.hosts.createGroup('Staging');
    await native.hosts.create(
      HostRow(
        id: 'forui-host-1',
        groupId: prod.id,
        name: 'Prod Web',
        user: 'root',
        hostname: '10.0.0.10',
        port: 22,
      ),
    );
    await native.settings.set(SettingsController.kVisualStyle, 'forui');
    SettingsController.visualStyle.value = VisualStyle.forui;

    // 1. 紧凑手机壳：主机页 + 设置页 + 新建主机页 + 分组选择 Sheet（含 Flexible）
    useCompact(tester);
    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    expect(find.byType(FBottomNavigationBar), findsOneWidget);
    expect(find.byType(FTextField), findsAtLeastNWidgets(1));
    expect(find.text('Prod Web'), findsOneWidget);

    // 切到设置 Tab，验证 Forui 体系选项与原版 FCard 渲染。
    final shell = Get.find<ShellController>();
    shell.switchTab(2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    expect(find.text('Forui'), findsOneWidget);
    expect(find.byType(FCard), findsAtLeastNWidgets(1));

    // 打开编辑主机页，验证表单（FTabs / FButton / FCard）零异常。
    shell.switchTab(0);
    await tester.pump();
    shell.openHostEdit();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
    expect(find.byType(FTabs), findsAtLeastNWidgets(1));
    expect(find.byType(FButton), findsAtLeastNWidgets(1));

    // 打开分组选择器（Column + Flexible 内嵌在 showFSheet 中），验证无无限约束崩溃。
    final pageCtx = tester.element(find.byType(FScaffold).last);
    showGroupPickerSheet(pageCtx, selectedGroupId: prod.id);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Staging'), findsOneWidget);
    await tester.tap(find.text('Staging'));
    await tester.pumpAndSettle();

    // 2. 平板常规壳：验证 FSidebarItem + 折叠为 Rail + 暗色模式零异常。
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1.0;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    Get.reset();
    Engine.register(native);
    SettingsController.visualStyle.value = VisualStyle.forui;

    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    expect(find.byType(FSidebarItem), findsAtLeastNWidgets(3));

    final settings = Get.find<SettingsController>();
    settings.setSidebarCollapsed(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.takeException(), isNull);

    settings.setThemeMode(ThemeMode.dark);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
  });
}

void _noop(int _) {}
