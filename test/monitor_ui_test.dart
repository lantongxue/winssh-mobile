import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/app.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/dart_engine.dart';
import 'package:winssh/state/hosts_controller.dart';
import 'package:winssh/state/sessions_controller.dart';
import 'package:winssh/state/settings_controller.dart';
import 'package:winssh/ui/button.dart';
import 'package:winssh/ui/field.dart';
import 'package:winssh/ui/header.dart';
import 'package:winssh/ui/icon_button.dart';
import 'package:winssh/ui/icons.dart';
import 'package:winssh/ui/style.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DartEngineApi engine;
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('monitor_ui_test_');
    engine = DartEngineApi.forTest(dbPath: '${tempDir.path}/test.db');
    Engine.register(engine);
    Get.testMode = true;
    SettingsController.visualStyle.value = VisualStyle.miuix;
    await engine.hosts.create(
      const HostRow(
        id: '',
        name: 'prod-api-01',
        user: 'root',
        hostname: '10.24.0.12',
      ),
    );
  });

  tearDown(() async {
    Get.reset();
    try {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    } on FileSystemException {
      // best-effort cleanup
    }
  });

  void useSize(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> connectFirstHostAndAuth(WidgetTester tester) async {
    await tester.tap(find.text('prod-api-01').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));

    // Stub host key TOFU dialog (wait for MiuixDialog slide-in animation)
    final trustBtn = find.widgetWithText(AppButton, 'Trust & continue');
    if (trustBtn.evaluate().isNotEmpty) {
      await tester.tap(trustBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
    }

    // Inline auth card
    final authField = find.descendant(
      of: find.byType(AppTextField),
      matching: find.byType(EditableText),
    );
    if (authField.evaluate().isNotEmpty) {
      await tester.enterText(authField.last, 'secret');
      await tester.tap(find.widgetWithText(AppButton, 'Connect'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }
  }

  testWidgets('终端标题栏不新增监控按钮，入口位于二级菜单内并可打开完整监控流程', (tester) async {
    useSize(tester, const Size(390, 844));
    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 400));

    await connectFirstHostAndAuth(tester);
    expect(tester.takeException(), isNull);

    // 确认终端标题栏仅保留原有按钮，无 activity 图标按钮
    final headerFinder = find.byType(AppHeader);
    expect(headerFinder, findsOneWidget);
    final activityInHeader = find.descendant(
      of: headerFinder,
      matching: find.byWidgetPredicate(
        (w) => w is AppIconButton && w.icon == AppIcons.activity,
      ),
    );
    expect(activityInHeader, findsNothing);

    // 打开终端右上角 [⋯] 二级菜单
    final menuBtn = find.descendant(
      of: headerFinder,
      matching: find.byWidgetPredicate(
        (w) => w is AppIconButton && w.icon == AppIcons.ellipsisVertical,
      ),
    );
    expect(menuBtn, findsOneWidget);
    await tester.tap(menuBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Server Performance Monitor'), findsOneWidget);
    await tester.tap(find.text('Server Performance Monitor'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // 概览页渲染核心卡片
    expect(tester.takeException(), isNull);
    expect(find.text('CPU Usage'), findsOneWidget);
    expect(find.text('Memory & Swap'), findsOneWidget);

    // 切换到进程页并打开进程详情抽屉
    await tester.tap(find.textContaining('Procs'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    expect(find.text('nginx'), findsOneWidget);

    await tester.tap(find.text('nginx').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    expect(find.text('Send SIGTERM'), findsOneWidget);
    expect(find.text('Open in SFTP'), findsOneWidget);

    // 关闭抽屉
    await tester.tapAt(const Offset(10, 40));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.takeException(), isNull);

    // 切换到策略页并修改间隔保存
    await tester.tap(find.text('Policy'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.takeException(), isNull);
    expect(find.text('Monitor View Interval'), findsOneWidget);
    await tester.tap(find.text('5s').first);
    await tester.pump();
    await tester.tap(find.widgetWithText(AppButton, 'Save Host Policy'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);

    final savedHost = Get.find<HostsController>().hosts.first;
    expect(savedHost.monitorIntervalSecs, 5);
  });

  testWidgets('平板横屏经二级菜单展开/收起右侧分屏性能监控面板', (tester) async {
    useSize(tester, const Size(1024, 768));
    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 400));

    await connectFirstHostAndAuth(tester);
    expect(tester.takeException(), isNull);

    final headerFinder = find.byType(AppHeader).first;
    // 确认平板终端标题栏同样不新增监控图标按钮
    final activityInHeader = find.descendant(
      of: headerFinder,
      matching: find.byWidgetPredicate(
        (w) => w is AppIconButton && w.icon == AppIcons.activity,
      ),
    );
    expect(activityInHeader, findsNothing);

    final menuBtn = find.descendant(
      of: headerFinder,
      matching: find.byWidgetPredicate(
        (w) => w is AppIconButton && w.icon == AppIcons.ellipsisVertical,
      ),
    );
    await tester.tap(menuBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('Server Performance Monitor'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // 右侧分屏面板展开且展示实时指标
    expect(find.text('Performance Monitor'), findsOneWidget);
    expect(find.text('CPU Usage'), findsOneWidget);

    // 二级菜单文案切换为收起
    await tester.tap(menuBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Hide Performance Monitor'), findsOneWidget);
    await tester.tap(find.text('Hide Performance Monitor'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('CPU Usage'), findsNothing);
  });

  testWidgets('非 Linux 主机经主机长按菜单直连并优雅降级展示不支持提示', (tester) async {
    await engine.hosts.create(
      const HostRow(
        id: '',
        name: 'mac-mini',
        user: 'admin',
        hostname: 'nonlinux.local',
      ),
    );
    useSize(tester, const Size(390, 844));
    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 400));

    await tester.longPress(find.text('mac-mini'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Server Performance Monitor'), findsOneWidget);
    await tester.tap(find.text('Server Performance Monitor'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));

    final trustBtn = find.widgetWithText(AppButton, 'Trust & continue');
    expect(trustBtn, findsOneWidget);
    await tester.tap(trustBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // 直连监控页自动弹出认证对话框
    final authField = find.descendant(
      of: find.byType(AppTextField),
      matching: find.byType(EditableText),
    );
    expect(authField, findsOneWidget);
    await tester.enterText(authField, 'secret');
    await tester.tap(find.widgetWithText(AppButton, 'Connect'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('Live Monitoring Unavailable'), findsOneWidget);
    expect(Get.find<SessionsController>().activeCount, 1);
  });

  for (final style in [VisualStyle.classic, VisualStyle.forui]) {
    testWidgets('视觉体系 ${style.name} 下监控页面正常渲染无溢出', (tester) async {
      SettingsController.visualStyle.value = style;
      useSize(tester, const Size(390, 844));
      await tester.pumpWidget(const WinSshApp());
      await tester.pump(const Duration(milliseconds: 400));

      await connectFirstHostAndAuth(tester);
      final headerFinder = find.byType(AppHeader);
      final menuBtn = find.descendant(
        of: headerFinder,
        matching: find.byWidgetPredicate(
          (w) => w is AppIconButton && w.icon == AppIcons.ellipsisVertical,
        ),
      );
      await tester.tap(menuBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('Server Performance Monitor'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      expect(find.text('CPU Usage'), findsOneWidget);
    });
  }
}
