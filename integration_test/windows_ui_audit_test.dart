/// Windows 桌面端实机 UI 全页溢出与渲染审计。
///
/// 使用真实 Windows 字体（Segoe UI / Microsoft YaHei UI / JetBrains Mono）与
/// 原生 Windows 渲染引擎遍历 App 所有页面、弹层、对话框、宽屏/窄屏与深浅色，
/// 捕获任何 RenderFlex overflow 或布局异常并按步骤汇总报告。
///
/// 运行：
///   `flutter test integration_test/windows_ui_audit_test.dart -d windows`
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/app.dart';
import 'package:winssh/domain/enums.dart';
import 'package:winssh/domain/models.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/dart_engine.dart';
import 'package:winssh/features/hosts/group_picker_sheet.dart';
import 'package:winssh/routes.dart';
import 'package:winssh/shell/shell_controller.dart';
import 'package:winssh/state/hosts_controller.dart';
import 'package:winssh/state/sessions_controller.dart';
import 'package:winssh/state/settings_controller.dart';
import 'package:winssh/ui/dialog.dart';
import 'package:winssh/ui/icons.dart';
import 'package:winssh/ui/menu.dart';
import 'package:winssh/ui/style.dart';

Future<void> _settleFrames(WidgetTester tester, [int ms = 350]) async {
  await tester.pump();
  await tester.pump(Duration(milliseconds: ms));
  await tester.pump();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Windows real-font UI overflow audit across all MIUIX screens', (
    tester,
  ) async {
    final errors = <String>[];
    var currentStep = 'startup';
    final origOnError = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      final full = details.toString();
      final lines = full.split('\n');
      final summary = lines
          .where(
            (l) =>
                l.contains('overflowed') ||
                l.contains('error-causing widget') ||
                l.contains('file:///') ||
                l.contains('creator:') ||
                l.contains('constraints:') ||
                l.contains('size:') ||
                l.contains('Exception'),
          )
          .take(10)
          .join('\n  ');
      errors.add('[$currentStep] $summary');
      debugPrint('AUDIT-ERROR [$currentStep]:\n  $summary');
    };

    final tempDir = await Directory.systemTemp.createTemp('win_ui_audit_');
    try {
      SharedPreferences.setMockInitialValues({});
      final native = DartEngineApi.forTest(dbPath: '${tempDir.path}/audit.db');
      Engine.register(native);

      // 预置 MIUIX 风格 + 丰富压力数据（长名称、标签、非标端口、S3、EasyTier、RDP）
      await native.settings.set(SettingsController.kVisualStyle, 'miuix');
      final gProd = await native.hosts.createGroup('Production Cluster');
      final gStaging = await native.hosts.createGroup('Staging Servers');

      await native.hosts.create(
        HostRow(
          id: 'ssh-1',
          name: 'prod-api-gateway-us-east-01',
          user: 'ubuntu',
          password: 'secret',
          hostname: '10.20.30.40',
          port: 2222,
          platform: 'ubuntu',
          groupId: gProd.id,
          tags: const ['prod', 'k8s'],
        ),
      );
      await native.hosts.create(
        HostRow(
          id: 'ssh-2',
          name: 'db-replica-primary-02',
          user: 'postgres',
          password: 'secret',
          hostname: '10.20.30.41',
          port: 22,
          platform: 'debian',
          authMethod: 'key',
          groupId: gProd.id,
          tags: const ['db'],
        ),
      );
      await native.hosts.create(
        HostRow(
          id: 's3-root',
          name: 'OSS Production Storage',
          user: 'AK',
          password: 'SK',
          hostname: 'https://oss-cn-hangzhou.aliyuncs.com',
          port: 0,
          kind: 's3',
          groupId: gStaging.id,
          s3Settings: const S3Settings(
            preset: 'aliyun',
            bucket: '',
            addressing: S3Addressing.virtualHost,
          ),
        ),
      );
      await native.hosts.create(
        HostRow(
          id: 's3-bucket',
          name: 'AWS Assets Bucket',
          user: 'AK',
          password: 'SK',
          hostname: 'https://s3.us-east-1.amazonaws.com',
          port: 0,
          kind: 's3',
          groupId: gStaging.id,
          s3Settings: const S3Settings(
            preset: 'aws',
            bucket: 'prod-assets-bucket-2026',
          ),
        ),
      );
      await native.hosts.create(
        HostRow(
          id: 'et-1',
          name: 'Office EasyTier Mesh',
          user: '',
          hostname: 'tcp://public.easytier.top:11010',
          port: 0,
          kind: 'easytier',
          groupId: gStaging.id,
        ),
      );
      await native.hosts.create(
        const HostRow(
          id: 'rdp-1',
          name: 'Windows Jumpbox RDP',
          user: 'Administrator',
          hostname: '192.168.100.5',
          port: 3389,
          kind: 'rdp',
          platform: 'windows',
        ),
      );

      // 1. 通过外层 ValueNotifier<Size?> 同步覆写布局约束与 MediaQuery.size，
      //    保证 Windows 真机窗口内能真实切换 RegularShell (1280×720) 与 CompactShell (390×844 / 320×640)。
      final viewportSize = ValueNotifier<Size?>(null);
      await tester.pumpWidget(
        ValueListenableBuilder<Size?>(
          valueListenable: viewportSize,
          builder: (context, forcedSize, child) {
            if (forcedSize == null) return child!;
            final mq = MediaQuery.of(context);
            return ColoredBox(
              color: Colors.black,
              child: Center(
                child: SizedBox(
                  width: forcedSize.width,
                  height: forcedSize.height,
                  child: MediaQuery(
                    data: mq.copyWith(size: forcedSize),
                    child: child!,
                  ),
                ),
              ),
            );
          },
          child: const WinSshApp(),
        ),
      );
      await _settleFrames(tester, 500);
      await _settleFrames(tester, 500);

      final settings = Get.find<SettingsController>();
      final shell = Get.find<ShellController>();
      final hosts = Get.find<HostsController>();
      final sessions = Get.find<SessionsController>();
      settings.setVisualStyle(VisualStyle.miuix);
      await _settleFrames(tester);

      Future<void> pushAndAudit(
        String label,
        String route, {
        dynamic arguments,
        Future<void> Function()? extra,
      }) async {
        currentStep = label;
        debugPrint('AUDIT-STEP $label');
        shell.push(route, arguments: arguments);
        await _settleFrames(tester, 450);
        if (extra != null) {
          await extra();
          await _settleFrames(tester, 300);
        }
        // 用当前活跃嵌套栈 pop 回来
        final navKey = Get.nestedKey(
          shell.navIdFor(isRegular: shell.regular),
        );
        if (navKey?.currentState?.canPop() == true) {
          navKey!.currentState!.pop();
          await _settleFrames(tester, 350);
        }
      }

      Future<void> openAndAudit(
        String label,
        VoidCallback openFn, {
        Future<void> Function()? extra,
      }) async {
        currentStep = label;
        debugPrint('AUDIT-STEP $label');
        openFn();
        await _settleFrames(tester, 450);
        if (extra != null) {
          await extra();
          await _settleFrames(tester, 300);
        }
        final navKey = Get.nestedKey(
          shell.navIdFor(isRegular: shell.regular),
        );
        if (navKey?.currentState?.canPop() == true) {
          navKey!.currentState!.pop();
          await _settleFrames(tester, 350);
        }
      }

      // ── A. 宽屏 RegularShell（MIUIX Light）──
      currentStep = 'wide/miuix-light/welcome+sidebar-expanded';
      debugPrint('AUDIT-STEP $currentStep');
      await _settleFrames(tester);

      // 收起侧栏再展开
      currentStep = 'wide/miuix-light/sidebar-collapsed';
      settings.setSidebarCollapsed(true);
      await _settleFrames(tester, 350);
      settings.setSidebarCollapsed(false);
      await _settleFrames(tester, 350);

      // 打开各个内容页
      final s3Host = hosts.hosts.firstWhere((h) => h.id == 's3-root');
      final sshHost = hosts.hosts.firstWhere((h) => h.id == 'ssh-1');
      final etHost = hosts.hosts.firstWhere((h) => h.id == 'et-1');

      await openAndAudit(
        'wide/miuix-light/s3-root',
        () => shell.openS3(s3Host.id),
      );
      await pushAndAudit(
        'wide/miuix-light/host-edit',
        Routes.hostEdit,
        extra: () async {
          // 切到 S3 与 EasyTier 分段
          if (find.text('S3').evaluate().isNotEmpty) {
            await tester.tap(find.text('S3').first);
            await _settleFrames(tester, 250);
          }
          if (find.text('EasyTier').evaluate().isNotEmpty) {
            await tester.tap(find.text('EasyTier').first);
            await _settleFrames(tester, 250);
          }
        },
      );
      await openAndAudit(
        'wide/miuix-light/easytier',
        () => shell.openEasyTier(etHost.id),
      );

      // 建立一个 stub SSH 会话以审计 Terminal（含首次 TOFU 主机钥弹窗与就绪终端）和 SFTP 文件列表。
      currentStep = 'wide/miuix-light/connect-ssh';
      final sessionEntry = await sessions.connect(sshHost);
      await _settleFrames(tester, 500);
      await openAndAudit(
        'wide/miuix-light/terminal+tofu',
        () => shell.openSession(sessionEntry.id),
        extra: () async {
          await _settleFrames(tester, 400);
          if (find.text('hostkey.trust'.tr).evaluate().isNotEmpty) {
            await tester.tap(find.text('hostkey.trust'.tr));
            await _settleFrames(tester, 500);
          }
          // 清理根栈残留弹层，确保后续页面不被遮挡
          while (Navigator.of(Get.context!, rootNavigator: true).canPop()) {
            Navigator.of(Get.context!, rootNavigator: true).pop();
            await _settleFrames(tester, 250);
          }
        },
      );
      await openAndAudit(
        'wide/miuix-light/sftp',
        () => shell.openSftp(sessionEntry.id),
      );

      await pushAndAudit('wide/miuix-light/sessions', Routes.sessions);
      await pushAndAudit('wide/miuix-light/transfers', Routes.transfers);
      await pushAndAudit('wide/miuix-light/downloads', Routes.downloads);
      await pushAndAudit('wide/miuix-light/settings', Routes.settings);
      await pushAndAudit('wide/miuix-light/keys', Routes.keys);
      await pushAndAudit('wide/miuix-light/known-hosts', Routes.knownHosts);
      await pushAndAudit('wide/miuix-light/backup', Routes.backup);
      await pushAndAudit('wide/miuix-light/backup-sync', Routes.backupSync);
      await pushAndAudit('wide/miuix-light/about', Routes.about);
      await pushAndAudit('wide/miuix-light/gallery', Routes.gallery);

      // ── B. 宽屏切换深色（MIUIX Dark）──
      currentStep = 'wide/miuix-dark/switch';
      settings.setThemeMode(ThemeMode.dark);
      await _settleFrames(tester, 350);
      await openAndAudit(
        'wide/miuix-dark/s3-root',
        () => shell.openS3(s3Host.id),
      );
      await pushAndAudit('wide/miuix-dark/settings', Routes.settings);
      await pushAndAudit('wide/miuix-dark/gallery', Routes.gallery);

      // ── C. 紧凑窄屏布局（CompactShell，390×844）──
      currentStep = 'compact/miuix-dark/resize';
      viewportSize.value = const Size(390, 660);
      await _settleFrames(tester, 450);
      debugPrint(
        'AUDIT-SIZE after compact resize: ${MediaQuery.sizeOf(Get.context!)} regular=${shell.regular}',
      );

      // 列表 ↔ 双列网格
      currentStep = 'compact/miuix-dark/hosts-list';
      settings.setHostsGridView(false);
      await _settleFrames(tester, 350);
      currentStep = 'compact/miuix-dark/hosts-grid';
      settings.setHostsGridView(true);
      await _settleFrames(tester, 350);
      settings.setHostsGridView(false);
      await _settleFrames(tester, 250);

      // 三个底部 Tab
      currentStep = 'compact/miuix-dark/tab-sessions';
      shell.switchTab(1);
      await _settleFrames(tester, 350);

      currentStep = 'compact/miuix-dark/tab-settings';
      shell.switchTab(2);
      await _settleFrames(tester, 350);

      // 窄屏浅色 + 弹层/对话框/菜单
      settings.setThemeMode(ThemeMode.light);
      await _settleFrames(tester, 300);

      currentStep = 'compact/miuix-light/settings-sheets';
      if (find.text('settings.visualStyle'.tr).evaluate().isNotEmpty) {
        await tester.tap(find.text('settings.visualStyle'.tr));
        await _settleFrames(tester, 400);
        Navigator.of(Get.context!, rootNavigator: true).pop();
        await _settleFrames(tester, 300);
      }
      if (find.text('settings.fontSize'.tr).evaluate().isNotEmpty) {
        await tester.tap(find.text('settings.fontSize'.tr));
        await _settleFrames(tester, 400);
        Navigator.of(Get.context!, rootNavigator: true).pop();
        await _settleFrames(tester, 300);
      }
      if (find.text('settings.scheme'.tr).evaluate().isNotEmpty) {
        await tester.tap(find.text('settings.scheme'.tr));
        await _settleFrames(tester, 400);
        Navigator.of(Get.context!, rootNavigator: true).pop();
        await _settleFrames(tester, 300);
      }

      // 分组选择弹层（MIUIX 窄屏）
      currentStep = 'compact/miuix-light/group-picker-sheet';
      final pickerFut = showGroupPickerSheet(
        Get.context!,
        selectedGroupId: gProd.id,
      );
      await _settleFrames(tester, 400);
      Navigator.of(Get.context!, rootNavigator: true).pop();
      await pickerFut;
      await _settleFrames(tester, 250);

      // 窄屏下再走一遍 S3 / SFTP / Terminal / HostEdit / Transfers / Downloads / BackupSync / Gallery
      shell.switchTab(0);
      await _settleFrames(tester, 300);

      await openAndAudit(
        'compact/miuix-light/s3-root',
        () => shell.openS3(s3Host.id),
      );
      await openAndAudit(
        'compact/miuix-light/sftp',
        () => shell.openSftp(sessionEntry.id),
      );
      await openAndAudit(
        'compact/miuix-light/terminal',
        () => shell.openSession(sessionEntry.id),
      );
      await pushAndAudit('compact/miuix-light/host-edit', Routes.hostEdit);
      await pushAndAudit('compact/miuix-light/transfers', Routes.transfers);

      // 切回 Settings Tab 审计 Downloads / BackupSync / Gallery（三者挂在 settingsTabPages 下）
      shell.switchTab(2);
      await _settleFrames(tester, 300);
      await pushAndAudit('compact/miuix-light/downloads', Routes.downloads);
      await pushAndAudit('compact/miuix-light/backup-sync', Routes.backupSync);
      await pushAndAudit('compact/miuix-light/gallery', Routes.gallery);
      shell.switchTab(0);
      await _settleFrames(tester, 250);

      // 对话框 / 确认框 / 上下文菜单压力测试
      currentStep = 'compact/miuix-light/confirm-dialog';
      final ctx = tester.element(find.byType(WinSshApp));
      final navCtx = Get.key.currentContext ?? ctx;
      final confirmFut = showAppConfirm(
        navCtx,
        title: '确认删除这个较长标题的主机配置',
        message: '此操作不可恢复，将会同时移除该主机的关联认证配置与本地缓存记录。',
        confirmLabel: '确认删除',
        cancelLabel: '取消',
        destructive: true,
      );
      await _settleFrames(tester, 350);
      Navigator.of(navCtx, rootNavigator: true).pop(false);
      await confirmFut;
      await _settleFrames(tester, 250);

      currentStep = 'compact/miuix-light/text-dialog';
      final textFut = showAppTextDialog(
        navCtx,
        title: '新建分组',
        label: '分组名称',
        hint: '例如：生产环境集群',
        confirmLabel: '创建',
      );
      await _settleFrames(tester, 350);
      Navigator.of(navCtx, rootNavigator: true).pop();
      await textFut;
      await _settleFrames(tester, 250);

      currentStep = 'compact/miuix-light/context-menu';
      final menuFut = showAppMenu(
        navCtx,
        const [
          AppMenuEntry(id: 'a', label: '连接终端', icon: AppIcons.terminal),
          AppMenuEntry(id: 'b', label: '打开 SFTP 文件管理', icon: AppIcons.folder),
          AppMenuEntry(
            id: 'c',
            label: '删除主机',
            icon: AppIcons.trash,
            danger: true,
            separatorBefore: true,
          ),
        ],
        anchorRect: const Rect.fromLTWH(24, 160, 200, 48),
      );
      await _settleFrames(tester, 350);
      Navigator.of(navCtx, rootNavigator: true).pop();
      await menuFut;
      await _settleFrames(tester, 250);

      // 窄屏切极窄窗口（320×640）再测一遍关键页面（Hosts 列表 + 网格 + Settings + Gallery）
      currentStep = 'narrow-320/miuix-light';
      viewportSize.value = const Size(320, 640);
      await _settleFrames(tester, 350);
      settings.setHostsGridView(true);
      await _settleFrames(tester, 350);
      settings.setHostsGridView(false);
      await _settleFrames(tester, 250);
      shell.switchTab(2);
      await _settleFrames(tester, 250);
      await pushAndAudit('narrow-320/miuix-light/gallery', Routes.gallery);

      // 恢复窗口尺寸与关闭会话
      viewportSize.value = null;
      viewportSize.dispose();
      sessions.close(sessionEntry);
      await _settleFrames(tester, 200);
    } finally {
      FlutterError.onError = origOnError;
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }

    if (errors.isNotEmpty) {
      debugPrint('=== AUDIT FAILED: ${errors.length} error(s) ===');
      for (var i = 0; i < errors.length; i++) {
        debugPrint('#${i + 1} ${errors[i]}');
      }
    }
    expect(
      errors,
      isEmpty,
      reason: '发现 ${errors.length} 处 UI 溢出或渲染异常：\n${errors.join('\n---\n')}',
    );
  });
}
