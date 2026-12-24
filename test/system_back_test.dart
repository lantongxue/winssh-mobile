import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/app.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/dart_engine.dart';
import 'package:winssh/features/sftp/sftp_controller.dart';
import 'package:winssh/shell/shell_controller.dart';
import 'package:winssh/ui/button.dart';
import 'package:winssh/ui/field.dart';
import 'package:winssh/ui/icon_button.dart';

/// 回归：嵌套 Navigator 场景下，手机系统返回键 / Android 预测返回手势
/// 必须先弹出当前活跃嵌套栈的子页（含 SFTP 逐级回上级目录），不能直接退回桌面，
/// 同时正确维护 `SystemNavigator.setFrameworkHandlesBack` 状态。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DartEngineApi native;
  late Directory tempDir;
  var systemPopCount = 0;
  bool? lastFrameworkHandlesBack;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('system_back_test_');
    native = DartEngineApi.forTest(dbPath: '${tempDir.path}/test.db');
    Engine.register(native);
    Get.testMode = true;
    systemPopCount = 0;
    lastFrameworkHandlesBack = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'SystemNavigator.pop') {
            systemPopCount++;
          } else if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
            lastFrameworkHandlesBack = call.arguments as bool?;
          }
          return null;
        });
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
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    Get.reset();
    try {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    } on FileSystemException {
      // best-effort 清理
    }
  });

  void useSize(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  /// 挂载应用并置为 resumed（让 WidgetsApp 像真机前台一样上报
  /// `SystemNavigator.setFrameworkHandlesBack`）。
  Future<void> mountResumed(WidgetTester tester, Size size) async {
    useSize(tester, size);
    await tester.pumpWidget(const WinSshApp());
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 250));
  }

  /// 触发一次系统返回并推进路由退场动画与 post-frame 通知。
  Future<void> pressSystemBack(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
  }

  testWidgets('手机端：进入新建主机子页后按系统返回键，退回主机页而不退出 App', (
    tester,
  ) async {
    await mountResumed(tester, const Size(390, 844));

    await tester.tap(find.byTooltip('Add host'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('New host'), findsOneWidget);
    expect(Get.find<ShellController>().dockVisible, isFalse);
    expect(lastFrameworkHandlesBack, isTrue);

    // 子页上弹出根级 Sheet（分组选择弹层）：第一次系统返回仅关闭弹层，仍停留在子页。
    await tester.tap(find.text('Default'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Select group'), findsOneWidget);
    await pressSystemBack(tester);
    expect(systemPopCount, 0);
    expect(find.text('Select group'), findsNothing);
    expect(find.text('New host'), findsOneWidget);
    expect(lastFrameworkHandlesBack, isTrue);

    // 第二次系统返回键：弹出「新建主机」，停留在主机页而不退出 App。
    await pressSystemBack(tester);
    expect(systemPopCount, 0);
    expect(find.text('New host'), findsNothing);
    expect(find.text('prod-web-01'), findsOneWidget);
    expect(Get.find<ShellController>().dockVisible, isTrue);
    expect(lastFrameworkHandlesBack, isFalse);

    // 回到主机根页后再按系统返回：放行退出 App。
    await pressSystemBack(tester);
    expect(systemPopCount, 1);
  });

  testWidgets('手机端：设置子页 → 系统返回回设置根页 → 再按返回切回主机 tab → 再按退出', (
    tester,
  ) async {
    await mountResumed(tester, const Size(390, 844));

    final shell = Get.find<ShellController>();
    shell.switchTab(2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    // 处于非首 tab：需拦截返回以便先回「主机」tab。
    expect(lastFrameworkHandlesBack, isTrue);

    // 滚动到「Known hosts」并继续多滑一段，避免落在悬浮 FloatingDock 背后。
    final settingsScrollable = find.byType(Scrollable).last;
    await tester.scrollUntilVisible(
      find.text('Known hosts'),
      120,
      scrollable: settingsScrollable,
    );
    await tester.drag(settingsScrollable, const Offset(0, -180));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('Known hosts'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('No trusted records'), findsOneWidget);
    expect(lastFrameworkHandlesBack, isTrue);

    // 第一次系统返回：离开「已知主机」，回到设置根页。
    await pressSystemBack(tester);
    expect(systemPopCount, 0);
    expect(find.text('No trusted records'), findsNothing);
    expect(shell.tab.value, 2);
    expect(lastFrameworkHandlesBack, isTrue);

    // 第二次系统返回：从设置根页切回主机 tab。
    await pressSystemBack(tester);
    expect(systemPopCount, 0);
    expect(shell.tab.value, 0);
    expect(lastFrameworkHandlesBack, isFalse);

    // 第三次系统返回：已在主机根页（depth=1, tab=0），放行退出。
    await pressSystemBack(tester);
    expect(systemPopCount, 1);
  });

  testWidgets('手机端：终端 → SFTP 深层目录，按系统返回逐级回上级 → 退回终端 → 退回主机', (
    tester,
  ) async {
    await mountResumed(tester, const Size(390, 844));

    // 点主机连接 → TOFU 信任 → 输入口令 → 进入就绪终端。
    await tester.tap(find.text('prod-web-01'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 300));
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
    expect(find.textContaining('Connected'), findsOneWidget);
    expect(lastFrameworkHandlesBack, isTrue);

    // 从终端页更多菜单进入 SFTP（默认打开 /home/deploy）。
    await tester.tap(find.byType(AppIconButton).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open SFTP'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 300));
    final sftp = Get.find<SftpController>();
    expect(sftp.path.value, '/home/deploy');
    expect(lastFrameworkHandlesBack, isTrue);

    // 第一次系统返回：/home/deploy → /home，仍留在 SFTP 页。
    await pressSystemBack(tester);
    expect(systemPopCount, 0);
    expect(sftp.path.value, '/home');

    // 第二次系统返回：/home → /，仍留在 SFTP 页。
    await pressSystemBack(tester);
    expect(systemPopCount, 0);
    expect(sftp.path.value, '/');

    // 第三次系统返回：已在根目录 /，弹出 SFTP 页回到终端页。
    await pressSystemBack(tester);
    expect(systemPopCount, 0);
    expect(Get.isRegistered<SftpController>(), isFalse);
    expect(find.textContaining('Connected'), findsOneWidget);
    expect(lastFrameworkHandlesBack, isTrue);

    // 第四次系统返回：弹出终端页回到主机页，不退出 App（活跃微卡 + 列表行均展示主机）。
    await pressSystemBack(tester);
    expect(systemPopCount, 0);
    expect(find.text('prod-web-01'), findsAtLeastNWidgets(1));
    expect(Get.find<ShellController>().dockVisible, isTrue);
    expect(lastFrameworkHandlesBack, isFalse);
  });

  testWidgets('平板端：内容栏打开新建主机后按系统返回键，退回欢迎页而不退出 App', (
    tester,
  ) async {
    await mountResumed(tester, const Size(1024, 768));

    await tester.tap(find.byTooltip('Add host').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('New host'), findsOneWidget);
    expect(lastFrameworkHandlesBack, isTrue);

    await pressSystemBack(tester);
    expect(systemPopCount, 0);
    expect(find.text('New host'), findsNothing);
    expect(find.text('Recent · Quick connect'), findsOneWidget);
    expect(lastFrameworkHandlesBack, isFalse);

    // 欢迎页根态再按系统返回：放行退出 App。
    await pressSystemBack(tester);
    expect(systemPopCount, 1);
  });
}
