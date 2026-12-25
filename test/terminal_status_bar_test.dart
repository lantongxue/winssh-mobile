import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/app.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/dart_engine.dart';
import 'package:winssh/features/terminal/terminal_page.dart';
import 'package:winssh/shell/shell_controller.dart';
import 'package:winssh/state/settings_controller.dart';
import 'package:winssh/ui/button.dart';
import 'package:winssh/ui/style.dart';
import 'package:winssh/ui/tokens.dart';

/// 回归：进入深色终端页后返回（或推入二级浅色页），浅色模式下的系统状态栏文字与
/// Android 导航栏图标必须即时恢复深色，不能残留终端页的白色状态栏样式；
/// 同时验证 Miuix / Classic / Forui 三套体系在手机与平板上均表现一致。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DartEngineApi native;
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('terminal_status_bar_');
    native = DartEngineApi.forTest(dbPath: '${tempDir.path}/test.db');
    Engine.register(native);
    Get.testMode = true;
    SettingsController.visualStyle.value = VisualStyle.miuix;
    await native.hosts.create(
      const HostRow(
        id: '',
        name: 'prod-web-01',
        user: 'root',
        hostname: '10.0.0.8',
      ),
    );
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    SettingsController.visualStyle.value = VisualStyle.miuix;
    Get.reset();
    try {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows 句柄占用，best-effort 清理。
    }
  });

  void configureMobileView(
    WidgetTester tester, {
    Size size = const Size(390, 844),
  }) {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    tester.view.padding = const FakeViewPadding(top: 44, bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(top: 44, bottom: 34);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.view.resetPadding();
      tester.view.resetViewPadding();
      tester.platformDispatcher.clearPlatformBrightnessTestValue();
    });
  }

  void expectDarkStatusBarText({Color? expectedNavColor}) {
    final style = SystemChrome.latestStyle;
    expect(style, isNotNull);
    expect(style!.statusBarIconBrightness, Brightness.dark);
    expect(style.statusBarBrightness, Brightness.light);
    expect(style.statusBarColor, Colors.transparent);
    expect(style.systemNavigationBarIconBrightness, Brightness.dark);
    if (expectedNavColor != null) {
      expect(style.systemNavigationBarColor, expectedNavColor);
    }
  }

  void expectLightStatusBarText({Color? expectedNavColor}) {
    final style = SystemChrome.latestStyle;
    expect(style, isNotNull);
    expect(style!.statusBarIconBrightness, Brightness.light);
    expect(style.statusBarBrightness, Brightness.dark);
    expect(style.statusBarColor, Colors.transparent);
    expect(style.systemNavigationBarIconBrightness, Brightness.light);
    if (expectedNavColor != null) {
      expect(style.systemNavigationBarColor, expectedNavColor);
    }
  }

  Future<void> enterTerminalFromHost(WidgetTester tester) async {
    await tester.tap(find.text('prod-web-01').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    // 首次连接会弹出 TOFU 主机密钥确认弹窗，先点「Trust & continue」关闭弹窗，
    // 确保返回按钮可点击且状态栏直接反映终端页本身。
    final trustBtn = find.widgetWithText(AppButton, 'Trust & continue');
    if (trustBtn.evaluate().isNotEmpty) {
      await tester.tap(trustBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.byType(TerminalPage), findsOneWidget);
  }

  Future<void> popBack(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Back'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
  }

  testWidgets('Miuix 浅色模式：进入终端状态栏变白，返回主页后恢复深色文字', (tester) async {
    configureMobileView(tester);
    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 400));

    expectDarkStatusBarText(expectedNavColor: AppTokens.miuixLight.background);

    await enterTerminalFromHost(tester);
    expectLightStatusBarText(expectedNavColor: AppTokens.miuixLight.terminalBg);

    await popBack(tester);
    expect(find.byType(TerminalPage), findsNothing);
    expectDarkStatusBarText(expectedNavColor: AppTokens.miuixLight.background);
  });

  testWidgets('Classic 浅色模式：进入深色终端状态栏正确变白，返回主页后恢复深色文字', (
    tester,
  ) async {
    await native.settings.set(SettingsController.kVisualStyle, 'classic');
    SettingsController.visualStyle.value = VisualStyle.classic;
    configureMobileView(tester);

    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 400));

    expectDarkStatusBarText(
      expectedNavColor: AppTokens.classicLight.background,
    );

    await enterTerminalFromHost(tester);
    expectLightStatusBarText(
      expectedNavColor: AppTokens.classicLight.terminalBg,
    );

    await popBack(tester);
    expect(find.byType(TerminalPage), findsNothing);
    expectDarkStatusBarText(
      expectedNavColor: AppTokens.classicLight.background,
    );
  });

  testWidgets('平板端（Forui 浅色模式）：从终端返回 WelcomePage 后状态栏恢复深色文字', (
    tester,
  ) async {
    await native.settings.set(SettingsController.kVisualStyle, 'forui');
    SettingsController.visualStyle.value = VisualStyle.forui;
    configureMobileView(tester, size: const Size(1024, 768));

    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 400));

    expectDarkStatusBarText(expectedNavColor: AppTokens.foruiLight.background);

    await enterTerminalFromHost(tester);
    expectLightStatusBarText(expectedNavColor: AppTokens.foruiLight.terminalBg);

    await popBack(tester);
    expect(find.byType(TerminalPage), findsNothing);
    expectDarkStatusBarText(expectedNavColor: AppTokens.foruiLight.background);
  });

  testWidgets('Miuix 浅色模式：从终端打开二级页（SFTP）恢复深色文字，退回终端再变白，退回主页恢复深色', (
    tester,
  ) async {
    configureMobileView(tester);
    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 400));

    await enterTerminalFromHost(tester);
    expectLightStatusBarText(expectedNavColor: AppTokens.miuixLight.terminalBg);

    final term = Get.find<TerminalController>();
    Get.find<ShellController>().openSftp(term.entry.id);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expectDarkStatusBarText(expectedNavColor: AppTokens.miuixLight.background);

    await popBack(tester);
    expect(find.byType(TerminalPage), findsOneWidget);
    expectLightStatusBarText(expectedNavColor: AppTokens.miuixLight.terminalBg);

    await popBack(tester);
    expect(find.byType(TerminalPage), findsNothing);
    expectDarkStatusBarText(expectedNavColor: AppTokens.miuixLight.background);
  });
}
