import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/app.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/dart_engine.dart';
import 'package:winssh/state/hosts_controller.dart';
import 'package:winssh/state/settings_controller.dart';
import 'package:winssh/ui/os_icon.dart';
import 'package:winssh/ui/style.dart';
import 'package:winssh/ui/tokens.dart';

/// V3 主机管理面板回归：列表↔网格切换与持久化、OS 平台徽标、分组快跳与折叠摘要、
/// 左滑快捷动作、长按「移动至分组」、冷启动空态引导、平板舰队总览与双体系渲染。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DartEngineApi native;
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('hosts_v3_ui_test_');
    native = DartEngineApi.forTest(dbPath: '${tempDir.path}/test.db');
    Engine.register(native);
    Get.testMode = true;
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

  test('normalizeOsPlatform & AppTokens V3 derived tokens', () {
    expect(normalizeOsPlatform('Ubuntu 24.04'), 'ubuntu');
    expect(normalizeOsPlatform('Debian 12'), 'debian');
    expect(normalizeOsPlatform('Alpine Linux'), 'alpine');
    expect(normalizeOsPlatform('Rocky Linux 9'), 'rocky');
    expect(normalizeOsPlatform('RHEL 9'), 'redhat');
    expect(normalizeOsPlatform('macOS Sonoma'), 'macos');
    expect(normalizeOsPlatform('Windows Server'), 'windows');
    expect(normalizeOsPlatform(''), isNull);

    expect(AppTokens.classicDark.hostCardRadius, AppRadius.lg);
    expect(AppTokens.classicDark.hostCardRadius, 22.0);
    expect(AppTokens.classicDark.cardHeader, isNot(AppTokens.classicDark.card));
    expect(AppTokens.classicDark.cardHeader, isNot(AppTokens.classicDark.card));
  });

  testWidgets('冷启动空态展示新建主机与 .wspbak 备份恢复双入口', (tester) async {
    useCompact(tester);
    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('No hosts yet'), findsOneWidget);
    expect(find.text('Add your first host'), findsOneWidget);
    expect(find.text('Restore from .wspbak backup'), findsOneWidget);

    // 点按恢复备份直达备份页。
    await tester.tap(find.text('Restore from .wspbak backup'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Backup & restore'), findsOneWidget);
  });

  testWidgets('列表↔双列网格切换、持久化、分组快跳、折叠 OS 预览与非标端口高亮', (
    tester,
  ) async {
    final g2 = await native.hosts.createGroup('Staging');
    await native.hosts.create(
      const HostRow(
        id: '',
        name: 'prod-web-01',
        user: 'root',
        hostname: '10.0.0.8',
        port: 22,
        platform: 'ubuntu',
        authMethod: 'key',
        tags: ['prod', 'nginx'],
      ),
    );
    await native.hosts.create(
      HostRow(
        id: '',
        groupId: g2.id,
        name: 'edge-hk-gw',
        user: 'ops',
        hostname: '47.242.19.88',
        port: 2222,
        platform: 'alpine',
        authMethod: 'key',
        tags: const ['hk'],
      ),
    );

    useCompact(tester);
    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 350));

    // 列表态：OS 平台徽标、行内标签、省略默认 22 端口、展示非标 2222 端口。
    expect(find.byType(OsPlatformTile), findsNWidgets(2));
    expect(find.text('prod'), findsOneWidget);
    expect(find.text('root@10.0.0.8'), findsOneWidget);
    expect(find.text('ops@47.242.19.88:2222'), findsOneWidget);

    // 回归：分组头右侧 ⋮ 按钮贴齐卡片右缘（不可因 Flexible+Spacer 居中偏移）。
    final moreIcons = find.byIcon(Icons.more_vert);
    // AppIcons.ellipsisVertical 映射到 CupertinoIcons.ellipsis_vertical，按右缘校验。
    expect(moreIcons, findsNothing);
    final sftpRight = tester.getTopRight(find.byTooltip('Quick SFTP').first).dx;
    final headerMoreCenter = tester.getCenter(
      find.byWidgetPredicate(
        (w) => w is Icon && w.size == 14.5,
      ).first,
    );
    expect(headerMoreCenter.dx, greaterThan(sftpRight - 36));

    // 折叠 Default 分组后，摘要栏右侧呈现 OsPlatformMiniDot 预览。
    await tester.tap(find.text('Default'));
    await tester.pumpAndSettle();
    expect(find.text('prod-web-01'), findsNothing);
    expect(find.byType(OsPlatformMiniDot), findsOneWidget);

    // 点分组快跳胶囊「Staging 1」：仅展示 Staging 分组。
    await tester.tap(find.text('Staging 1'));
    await tester.pumpAndSettle();
    expect(find.text('edge-hk-gw'), findsOneWidget);
    expect(find.text('Default'), findsNothing);

    // 切回 All 2。
    await tester.tap(find.text('All 2'));
    await tester.pumpAndSettle();

    // 切换至双列卡片网格视图并校验持久化。
    await tester.tap(find.byTooltip('Switch to grid view'));
    await tester.pumpAndSettle();
    expect(Get.find<SettingsController>().hostsGridView.value, isTrue);
    expect(
      await native.settings.get(SettingsController.kHostsViewMode),
      'grid',
    );
    expect(find.byTooltip('Switch to list view'), findsOneWidget);
    expect(find.text('SFTP'), findsAtLeastNWidgets(1));

    // 切回分组列表。
    await tester.tap(find.byTooltip('Switch to list view'));
    await tester.pumpAndSettle();
    expect(Get.find<SettingsController>().hostsGridView.value, isFalse);
  });

  testWidgets('长按菜单「移动至其他分组」可把主机迁到目标分组', (tester) async {
    final g2 = await native.hosts.createGroup('Production');
    final h = await native.hosts.create(
      const HostRow(
        id: '',
        name: 'web-move-01',
        user: 'root',
        hostname: '10.0.0.9',
        platform: 'debian',
      ),
    );

    useCompact(tester);
    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 350));

    await tester.longPress(find.text('web-move-01'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Move to group…'));
    await tester.pumpAndSettle();

    // 在分组弹层中选中 Production。
    await tester.tap(find.text('Production').last);
    await tester.pumpAndSettle();

    expect(Get.find<HostsController>().byId(h.id)!.groupId, g2.id);

    // 消化 Toast 计时器。
    await tester.pump(const Duration(milliseconds: 2500));
  });

  testWidgets('行内左滑露出 SFTP / 编辑 / 删除快捷胶囊（默认 UI 与 Miuix 零异常）', (
    tester,
  ) async {
    await native.hosts.create(
      const HostRow(
        id: '',
        name: 'swipe-host-01',
        user: 'root',
        hostname: '10.0.0.12',
        platform: 'rocky',
      ),
    );

    useCompact(tester);
    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 350));

    await tester.drag(find.text('swipe-host-01'), const Offset(-140, 0));
    await tester.pumpAndSettle();

    expect(find.text('SFTP'), findsOneWidget);
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);

    // 切换默认体系确保无布局或渲染异常。
    Get.find<SettingsController>().setVisualStyle(VisualStyle.classic);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('平板常规壳渲染 V3 舰队总览欢迎态与收起态 OS 快捷轨', (tester) async {
    await native.hosts.create(
      const HostRow(
        id: '',
        name: 'tablet-prod-01',
        user: 'root',
        hostname: '10.0.0.88',
        platform: 'ubuntu',
      ),
    );

    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const WinSshApp());
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('Recent · Quick connect'), findsOneWidget);
    expect(find.text('tablet-prod-01'), findsNWidgets(2));

    // 收起侧栏：48px 窄轨呈现 OS 快捷瓦片。
    await tester.tap(find.byTooltip('Collapse sidebar'));
    await tester.pumpAndSettle();
    expect(find.byType(OsPlatformTile), findsAtLeastNWidgets(2));
  });
}
