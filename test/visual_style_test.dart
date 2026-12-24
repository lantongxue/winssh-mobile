import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/app.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/dart_engine.dart';
import 'package:winssh/state/settings_controller.dart';
import 'package:winssh/ui/badge.dart';
import 'package:winssh/ui/breadcrumb.dart';
import 'package:winssh/ui/button.dart';
import 'package:winssh/ui/dialog.dart';
import 'package:winssh/ui/feedback.dart';
import 'package:winssh/ui/field.dart';
import 'package:winssh/ui/floating_dock.dart';
import 'package:winssh/ui/icons.dart';
import 'package:winssh/ui/list_item.dart';
import 'package:winssh/ui/menu.dart';
import 'package:winssh/ui/segmented.dart';
import 'package:winssh/ui/sheet.dart';
import 'package:winssh/ui/slider.dart';
import 'package:winssh/ui/style.dart';
import 'package:winssh/ui/surface.dart';
import 'package:winssh/ui/theme.dart';
import 'package:winssh/ui/toggle.dart';
import 'package:winssh/ui/tokens.dart';

/// 双视觉系统（§7.1 / §7.7）：默认经典 M3、玻璃可选；切换即时生效 + 持久化。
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
  });

  tearDown(() async {
    SettingsController.visualStyle.value = VisualStyle.classic;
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

  testWidgets('默认经典：App 根渲染 FlClash 满格 lens dock 而非 GlassTabBar', (tester) async {
    useCompact(tester);
    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    expect(SettingsController.visualStyle.value, VisualStyle.classic);
    expect(find.byType(FloatingDock), findsOneWidget);
    expect(find.byType(AppDockBar), findsOneWidget);
    expect(find.byType(GlassTabBar), findsNothing);
  });

  testWidgets('经典组件：Switch/Button/Segmented/ListItem 走 M3 内核', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light, style: VisualStyle.classic),
        home: Scaffold(
          body: ListView(
            children: [
              AppSwitch(value: true, onChanged: (_) {}),
              AppButton(label: '连接', onPressed: () {}),
              AppSegmentedControl<String>(
                segments: const [
                  AppSegment(value: 'a', label: 'A'),
                  AppSegment(value: 'b', label: 'B'),
                ],
                value: 'a',
                onChanged: (_) {},
              ),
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
    expect(find.byType(GlassSwitch), findsNothing);
    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.byType(SegmentedButton<String>), findsOneWidget);
    expect(find.byType(ListTile), findsNWidgets(2));
    expect(find.byType(GlassListTile), findsNothing);
  });

  testWidgets('玻璃回归：buildAppTheme(glass) 仍走 Glass 内核', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light, style: VisualStyle.glass),
        home: Scaffold(
          body: ListView(
            children: [
              AppSwitch(value: true, onChanged: (_) {}),
              AppGroup(children: [AppListItem(title: '行一', onTap: () {})]),
            ],
          ),
        ),
      ),
    );

    expect(find.byType(GlassSwitch), findsOneWidget);
    expect(find.byType(GlassListTile), findsOneWidget);
  });

  testWidgets('切换即时生效：classic → glass 后 App 根换 GlassTabBar', (tester) async {
    useCompact(tester);
    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(AppDockBar), findsOneWidget);

    Get.find<SettingsController>().setVisualStyle(VisualStyle.glass);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byType(GlassTabBar), findsOneWidget);
    expect(find.byType(AppDockBar), findsNothing);
    // 持久化（§7.7）：备份往返不丢该键。
    expect(await native.settings.get(SettingsController.kVisualStyle), 'glass');
  });

  testWidgets('经典 dock：满格 lens 几何与 FlClash 同值（94×54 @274 bar）', (tester) async {
    const t = AppTokens.classicDark;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.dark, style: VisualStyle.classic),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 274,
              child: AppDockBar(
                items: const [
                  FloatingDockItem(icon: AppIcons.server, label: '主机'),
                  FloatingDockItem(icon: AppIcons.terminal, label: '会话'),
                  FloatingDockItem(icon: AppIcons.settings, label: '设置'),
                ],
                index: 0,
                onTap: (_) {},
              ),
            ),
          ),
        ),
      ),
    );

    // lens = 单元格 + 重叠量：(266 + 8×2)/3 = 94 宽、62−8 = 54 高。
    final lens = find.byWidgetPredicate(
      (w) =>
          w is DecoratedBox &&
          w.decoration is ShapeDecoration &&
          (w.decoration as ShapeDecoration).color == t.surfaceContainerHighest,
    );
    expect(lens, findsOneWidget);
    expect(tester.getSize(lens), const Size(94, 54));
    // 选中项前景在 lens 下着 primary（双份内容裁切）。
    final label = tester.widget<Text>(find.text('主机').last);
    expect(label.style!.color, t.primary);
  });

  test('token 超集：classic 与 glass 取值不同，terminal 恒深同值', () {
    const c = AppTokens.classicLight;
    const g = AppTokens.light;
    expect(c.primary, isNot(g.primary));
    expect(c.secondaryContainer, const Color(0xFFE8ECF5));
    expect(c.teal, const Color(0xFF0F9D7E));
    expect(AppTokens.classicDark.background, const Color(0xFF09090C));
    expect(AppTokens.classicDark.magenta, const Color(0xFFE42B87));
    expect(c.terminalBg, g.terminalBg);
    expect(AppTokens.forStyle(VisualStyle.classic, Brightness.dark).primary,
        AppTokens.classicDark.primary);
  });

  testWidgets('MIUIX 组件：核心控件全部走 flutter_miuix 原版内核', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light, style: VisualStyle.miuix),
        home: MiuixThemeBridge(
          child: Scaffold(
            body: ListView(
              children: [
                AppSwitch(value: true, onChanged: (_) {}),
                AppCheckbox(value: true, onChanged: (_) {}),
                AppButton(label: '连接', onPressed: () {}),
                AppSlider(value: 0.5, divisions: 4, onChanged: (_) {}),
                AppSegmentedControl<String>(
                  segments: const [
                    AppSegment(value: 'a', label: 'A'),
                    AppSegment(value: 'b', label: 'B'),
                  ],
                  value: 'a',
                  onChanged: (_) {},
                ),
                const AppTextField(hint: '搜索'),
                AppBreadcrumb(segments: const ['home', 'etc'], onTap: (_) {}),
                const AppBadge(label: 'SSH', tone: AppBadgeTone.primary),
                const AppSpinner(),
                const AppProgress(value: 0.6),
                AppGroup(
                  title: '分组',
                  children: [
                    AppListItem(title: '行一', onTap: () {}),
                    AppListItem(title: '行二', onTap: () {}),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.byType(MiuixSwitch), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
    expect(find.byType(GlassSwitch), findsNothing);

    expect(find.byType(MiuixCheckbox), findsOneWidget);
    expect(find.byType(MiuixButton), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.byType(MiuixSlider), findsOneWidget);
    expect(find.byType(Slider), findsNothing);
    expect(find.byType(MiuixTabRowWithContour), findsOneWidget);
    expect(find.byType(SegmentedButton<String>), findsNothing);
    expect(find.byType(MiuixTextField), findsOneWidget);
    expect(find.byType(MiuixBreadcrumbBar), findsOneWidget);
    expect(find.byType(MiuixBadge), findsOneWidget);
    expect(find.byType(MiuixInfiniteProgressIndicator), findsOneWidget);
    expect(find.byType(MiuixLinearProgressIndicator), findsOneWidget);
    expect(find.byType(MiuixSmallTitle), findsOneWidget);
    expect(find.byType(MiuixCard), findsOneWidget);
    expect(find.byType(MiuixHorizontalDivider), findsOneWidget);
    expect(find.byType(MiuixBasicComponent), findsNWidgets(2));
    expect(find.byType(ListTile), findsNothing);
    expect(find.byType(GlassListTile), findsNothing);
  });

  testWidgets('MIUIX 切换即时生效：classic → miuix 后渲染原版悬浮 MiuixGlassNavigationBar 与 MiuixScaffold', (
    tester,
  ) async {
    useCompact(tester);
    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(AppDockBar), findsOneWidget);

    Get.find<SettingsController>().setVisualStyle(VisualStyle.miuix);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byType(MiuixGlassNavigationBar), findsOneWidget);
    expect(find.byType(MiuixScaffold), findsAtLeastNWidgets(1));
    expect(find.byType(MiuixTopAppBar), findsAtLeastNWidgets(1));
    expect(find.byType(AppDockBar), findsNothing);
    expect(find.byType(GlassTabBar), findsNothing);
    expect(await native.settings.get(SettingsController.kVisualStyle), 'miuix');

    // 验证重启加载持久化恢复 VisualStyle.miuix。
    SettingsController.visualStyle.value = VisualStyle.classic;
    await Get.find<SettingsController>().load();
    expect(SettingsController.visualStyle.value, VisualStyle.miuix);
  });

  testWidgets('MIUIX 对话框与弹层正常交互返回', (tester) async {
    bool? confirmed;
    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light, style: VisualStyle.miuix),
        home: MiuixThemeBridge(
          child: Builder(
            builder: (ctx) => Scaffold(
              body: Column(
                children: [
                  AppButton(
                    label: 'open-confirm',
                    onPressed: () async {
                      confirmed = await showAppConfirm(
                        ctx,
                        title: '删除确认',
                        message: '确定删除吗？',
                        confirmLabel: '删除',
                        cancelLabel: '取消',
                        destructive: true,
                      );
                    },
                  ),
                  AppButton(
                    label: 'open-sheet',
                    onPressed: () async {
                      picked = await showAppSheet<String>(
                        ctx,
                        title: '选择风格',
                        child: Builder(
                          builder: (sheetCtx) => AppListItem(
                            title: 'HyperOS',
                            onTap: () => Navigator.of(sheetCtx).pop('miuix'),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open-confirm'));
    await tester.pumpAndSettle();
    expect(find.text('删除确认'), findsOneWidget);
    expect(find.byType(MiuixButton), findsAtLeastNWidgets(2));
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(confirmed, isTrue);

    await tester.tap(find.text('open-sheet'));
    await tester.pumpAndSettle();
    expect(find.text('选择风格'), findsOneWidget);
    await tester.tap(find.text('HyperOS'));
    await tester.pumpAndSettle();
    expect(picked, 'miuix');
  });

  test('MIUIX token 与 flutter_miuix 原版色表精确对齐', () {
    final lightMiuix = lightColorScheme();
    final darkMiuix = darkColorScheme();
    expect(AppTokens.miuixLight.background, lightMiuix.surface);
    expect(AppTokens.miuixLight.card, lightMiuix.surfaceContainer);
    expect(AppTokens.miuixLight.primary, lightMiuix.primary);
    expect(AppTokens.miuixLight.destructive, lightMiuix.error);
    expect(AppTokens.miuixLight.cardShadow, isNull);
    expect(AppTokens.miuixLight.cardBorder, const Color(0x00000000));

    expect(AppTokens.miuixDark.background, darkMiuix.surface);
    expect(AppTokens.miuixDark.card, darkMiuix.surfaceContainer);
    expect(AppTokens.miuixDark.primary, darkMiuix.primary);
    expect(AppTokens.miuixDark.destructive, darkMiuix.error);
    expect(AppTokens.miuixDark.terminalBg, AppTokens.classicDark.terminalBg);
    expect(
      AppTokens.forStyle(VisualStyle.miuix, Brightness.dark).primary,
      darkMiuix.primary,
    );
  });

  testWidgets('MIUIX 端到端烟测：三 Tab 导航 / 设置页视觉风格切换 / 新建主机页 / 上下文菜单零异常', (
    tester,
  ) async {
    useCompact(tester);
    await native.settings.set(SettingsController.kVisualStyle, 'miuix');
    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 250));

    // 1. 底部悬浮 MiuixGlassNavigationBar 切换三个 Tab（主机 → 会话 → 设置）
    expect(find.byType(MiuixGlassNavigationBar), findsOneWidget);
    final dock = find.byType(MiuixGlassNavigationBar);

    await tester.tap(find.descendant(of: dock, matching: find.text('dock.sessions'.tr)));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.descendant(of: dock, matching: find.text('dock.settings'.tr)));
    await tester.pump(const Duration(milliseconds: 300));

    // 设置页顶部同步横幅与分组走 MiuixCard + MiuixSmallTitle + MiuixBasicComponent，
    // 打开视觉风格选择弹层可见三种风格选项。
    expect(find.byType(MiuixCard), findsAtLeastNWidgets(2));
    expect(find.byType(MiuixSmallTitle), findsAtLeastNWidgets(1));
    await tester.tap(find.text('settings.visualStyle'.tr));
    await tester.pumpAndSettle();
    expect(find.text('settings.styleClassic'.tr), findsOneWidget);
    expect(find.text('settings.styleGlass'.tr), findsOneWidget);
    expect(find.text('settings.styleMiuix'.tr), findsAtLeastNWidgets(1));
    await tester.tap(find.text('settings.styleMiuix'.tr).last);
    await tester.pumpAndSettle();

    // 2. 切回主机页并打开新建主机二级页（MiuixSmallTopAppBar + MiuixTabRowWithContour + MiuixCard）
    await tester.tap(find.descendant(of: dock, matching: find.text('dock.hosts'.tr)));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byTooltip('hosts.add'.tr));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(MiuixSmallTopAppBar), findsOneWidget);
    expect(find.byType(MiuixTabRowWithContour), findsAtLeastNWidgets(1));
    expect(find.byType(MiuixCard), findsAtLeastNWidgets(1));

    // 3. 切深色模式同样无异常
    Get.find<SettingsController>().setThemeMode(ThemeMode.dark);
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
  });

  testWidgets('MIUIX 上下文菜单：弹出与选中回调正常触发', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.dark, style: VisualStyle.miuix),
        home: MiuixThemeBridge(
          child: Scaffold(
            body: Center(
              child: Builder(
                builder: (btnCtx) => AppButton(
                  label: 'open-menu',
                  onPressed: () => showAppMenu(btnCtx, [
                    AppMenuEntry(
                      id: 'edit',
                      label: '编辑主机',
                      icon: AppIcons.pencil,
                      onTap: () => tapped = true,
                    ),
                    const AppMenuEntry(
                      id: 'delete',
                      label: '删除',
                      icon: AppIcons.trash,
                      danger: true,
                      separatorBefore: true,
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open-menu'));
    await tester.pumpAndSettle();
    expect(find.text('编辑主机'), findsOneWidget);
    expect(find.byType(MiuixHorizontalDivider), findsOneWidget);

    await tester.tap(find.text('编辑主机'));
    await tester.pumpAndSettle();
    expect(tapped, isTrue);
  });

  testWidgets('MIUIX 紧凑输入框在 184×41 窄高约束下无底部溢出', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light, style: VisualStyle.miuix),
        home: const MiuixThemeBridge(
          child: Scaffold(
            body: Center(
              child: SizedBox(
                width: 184,
                height: 41,
                child: AppTextField(
                  hint: '筛选',
                  dense: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(MiuixTextField), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
