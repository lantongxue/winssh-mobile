import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/app.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/dart_engine.dart';
import 'package:winssh/routes.dart';
import 'package:winssh/state/sessions_controller.dart';
import 'package:winssh/ui/button.dart';
import 'package:winssh/ui/field.dart';
import 'package:winssh/ui/icon_button.dart';
import 'package:winssh/ui/tokens.dart';

/// V2 现代化升级回归：终端菜单 SFTP、主机行快捷 SFTP、后台会话回切条与会话实时终端预览。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DartEngineApi native;
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('v2_ui_test_');
    native = DartEngineApi.forTest(dbPath: '${tempDir.path}/test.db');
    Engine.register(native);
    Get.testMode = true;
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
    Get.reset();
    try {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    } on FileSystemException {
      // best-effort 清理
    }
  });

  void useCompact(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  test('V2 现代极简语义色 token 完整定义且深浅双档可区分', () {
    const dark = AppTokens.classicDark;
    const light = AppTokens.classicLight;
    expect(dark.background, const Color(0xFF09090C));
    expect(dark.card, const Color(0xFF121217));
    expect(dark.teal, const Color(0xFF43C1A0));
    expect(dark.magenta, const Color(0xFFE42B87));
    expect(dark.coral, const Color(0xFFD9886A));
    expect(dark.sky, const Color(0xFF38BDF8));
    expect(light.background, const Color(0xFFF3F4F8));
    expect(light.card, const Color(0xFFFFFFFF));
    expect(light.primary, const Color(0xFF1D5FD6));
    expect(dark.previewBg, light.previewBg);
    expect(dark.terminalChrome, light.terminalChrome);
  });

  testWidgets(
    'V2 全链路：终端菜单 SFTP + 主机页活跃回切条 + 会话中心 2 行实时终端预览',
    (tester) async {
      useCompact(tester);
      await tester.pumpWidget(const WinSshApp());
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));

      // 主机行尾部提供快捷 SFTP 入口。
      expect(find.byTooltip('Quick SFTP'), findsOneWidget);

      // 点按主机进入终端，走完 TOFU + 认证进入 ready。
      await tester.tap(find.text('prod-web-01'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.widgetWithText(AppButton, 'Trust & continue'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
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

      // 就绪后终端顶栏不直接展示 SFTP，入口保留在更多菜单中。
      expect(find.text('SFTP'), findsNothing);
      await tester.tap(find.byType(AppIconButton).last);
      await tester.pumpAndSettle();
      expect(find.text('Open SFTP'), findsOneWidget);
      await tester.tap(find.text('Open SFTP'));
      await tester.pumpAndSettle();
      final sessions = Get.find<SessionsController>();
      expect(sessions.activeCount, 1);
      final entry = sessions.entries.first;
      expect(sessions.hasActiveSessionForHost(entry.host.id), isTrue);

      // 返回主机页：标题旁出现交互式在线胶囊 + 顶部运行中会话直跳微卡条，点「全部会话 →」直达会话页。
      Get.back(id: NavIds.hosts);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      Get.back(id: NavIds.hosts);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('1 live'), findsAtLeastNWidgets(1));
      expect(find.text('Live sessions'), findsOneWidget);

      await tester.tap(find.text('All sessions →'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // 会话中心渲染活跃卡片与终端预览区。
      expect(find.text('prod-web-01'), findsOneWidget);
      expect(find.textContaining('Active · 1'), findsOneWidget);
    },
  );
}
