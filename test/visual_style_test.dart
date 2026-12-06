import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/app.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/dart_engine.dart';
import 'package:winssh/state/settings_controller.dart';
import 'package:winssh/ui/button.dart';
import 'package:winssh/ui/floating_dock.dart';
import 'package:winssh/ui/icons.dart';
import 'package:winssh/ui/list_item.dart';
import 'package:winssh/ui/segmented.dart';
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
}
