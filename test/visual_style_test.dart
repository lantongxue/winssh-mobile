import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/app.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/dart_engine.dart';
import 'package:winssh/state/settings_controller.dart';
import 'package:winssh/ui/button.dart';
import 'package:winssh/ui/floating_dock.dart';
import 'package:winssh/ui/icons.dart';
import 'package:winssh/ui/list_item.dart';
import 'package:winssh/ui/style.dart';
import 'package:winssh/ui/surface.dart';
import 'package:winssh/ui/theme.dart';
import 'package:winssh/ui/toggle.dart';

/// 默认 Material UI 与 Miuix 两套视觉体系的回归测试。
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
}

void _noop(int _) {}
