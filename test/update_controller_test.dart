import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/dart_engine.dart';
import 'package:winssh/features/settings/about_page.dart';
import 'package:winssh/features/settings/update_sheet.dart';
import 'package:winssh/l10n/translations.dart';
import 'package:winssh/state/settings_controller.dart';
import 'package:winssh/state/update_controller.dart';
import 'package:winssh/ui/button.dart';
import 'package:winssh/ui/style.dart';
import 'package:winssh/ui/theme.dart';
import 'package:winssh/updater/platform_bridge.dart';
import 'package:winssh/updater/update_models.dart';
import 'package:winssh/updater/update_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late DartEngineApi native;
  late HttpServer server;
  late List<int> apkBytes;
  late String apkSha256;
  late String serverLatestVersion;
  late bool serverShouldFail;
  late int checkHits;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('update_ctrl_test_');
    native = DartEngineApi.forTest(dbPath: '${tempDir.path}/test.db');
    Engine.register(native);
    Get.testMode = true;
    SettingsController.visualStyle.value = VisualStyle.classic;

    apkBytes = utf8.encode('fake-apk-binary-payload-for-test');
    apkSha256 = sha256.convert(apkBytes).toString();
    serverLatestVersion = '0.0.2';
    serverShouldFail = false;
    checkHits = 0;

    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      if (req.uri.path == '/api/v1/mobile/update') {
        checkHits++;
        if (serverShouldFail) {
          req.response
            ..statusCode = 502
            ..write('bad gateway');
          await req.response.close();
          return;
        }
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'update_available': true,
              'latest': serverLatestVersion,
              'notes': '## v$serverLatestVersion\n\n### 新功能\n- 自动更新支持',
              'published_at': '2026-12-24T08:00:00Z',
              'release_url':
                  'https://github.com/lantongxue/winssh-mobile/releases/tag/v$serverLatestVersion',
              'assets': [
                {
                  'kind': 'apk',
                  'name': 'winssh-v$serverLatestVersion-arm64-v8a.apk',
                  'url':
                      'http://127.0.0.1:${server.port}/dl/winssh-v$serverLatestVersion-arm64-v8a.apk',
                  'size': apkBytes.length,
                  'sha256': apkSha256,
                },
              ],
            }),
          );
        await req.response.close();
        return;
      }
      if (req.uri.path.startsWith('/dl/')) {
        req.response
          ..statusCode = 200
          ..contentLength = apkBytes.length
          ..add(apkBytes);
        await req.response.close();
        return;
      }
      req.response.statusCode = 404;
      await req.response.close();
    });
  });

  tearDown(() async {
    Get.reset();
    await server.close(force: true);
    try {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows SQLite 句柄清理兜底。
    }
  });

  UpdateService createService() => UpdateService(
    endpoint: 'http://127.0.0.1:${server.port}/api/v1/mobile/update',
    httpClientFactory: () => _RealHttpOverrides().createHttpClient(null),
    updatesRootOverride: '${tempDir.path}/updates',
  );

  group('UpdateController lifecycle & state', () {
    test('auto-checks on launch, respects 24h interval and skipped version', () async {
      var now = DateTime(2026, 12, 24, 12, 0);
      final presented = <AvailableUpdate>[];
      final bridge = _FakePlatformBridge(
        const AppRuntimeInfo(
          version: '0.0.1',
          os: 'android',
          arch: 'arm64',
          supportedAbis: ['arm64-v8a'],
        ),
      );

      final c = Get.put(
        UpdateController(
          service: createService(),
          platformBridge: bridge,
          enableAutoCheck: true,
          clock: () => now,
          onPresentUpdate: presented.add,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect(checkHits, 1);
      expect(presented, hasLength(1));
      expect(presented.single.version, '0.0.2');
      expect(c.hasUnacknowledgedUpdate, isTrue);

      // 不足 24 小时回前台不重复请求。
      now = now.add(const Duration(hours: 12));
      c.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(checkHits, 1);

      // 跳过 0.0.2 后满 24 小时再查：不弹窗，但有更高版本 0.0.3 时再次弹出。
      await c.skipVersion('0.0.2');
      expect(c.hasUnacknowledgedUpdate, isFalse);

      now = now.add(const Duration(hours: 13));
      c.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(checkHits, 2);
      expect(presented, hasLength(1));

      serverLatestVersion = '0.0.3';
      now = now.add(const Duration(hours: 25));
      c.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(checkHits, 3);
      expect(presented, hasLength(2));
      expect(presented.last.version, '0.0.3');
    });

    test('persists preferences under app.update_preferences isolated from desktop key', () async {
      await native.settings.set(
        'update.preferences',
        '{"auto_check_updates":false,"skipped_version":"0.1.13"}',
      );
      final bridge = _FakePlatformBridge(
        const AppRuntimeInfo(version: '0.0.1', os: 'android', arch: 'arm64'),
      );
      final c = Get.put(
        UpdateController(
          service: createService(),
          platformBridge: bridge,
          enableAutoCheck: false,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // 不受桌面端 update.preferences 影响。
      expect(c.autoCheckUpdates.value, isTrue);
      expect(c.skippedVersion.value, '');

      await c.setAutoCheckUpdates(false);
      await c.skipVersion('v0.0.2');

      final mobileRaw = await native.settings.get(
        UpdateController.kUpdatePreferences,
      );
      expect(
        UpdatePreferences.decode(mobileRaw),
        const UpdatePreferences(autoCheckUpdates: false, skippedVersion: '0.0.2'),
      );
      // 桌面端键原样保留。
      expect(
        await native.settings.get('update.preferences'),
        '{"auto_check_updates":false,"skipped_version":"0.1.13"}',
      );
    });

    test('Android download -> verify -> installReady (including permission retry)', () async {
      final bridge = _FakePlatformBridge(
        const AppRuntimeInfo(
          version: '0.0.1',
          os: 'android',
          arch: 'arm64',
          supportedAbis: ['arm64-v8a'],
        ),
      );
      final c = Get.put(
        UpdateController(
          service: createService(),
          platformBridge: bridge,
          enableAutoCheck: false,
          onPresentUpdate: (_) {},
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final update = await c.checkNow();
      expect(update, isNotNull);

      await c.startDownload(update!);
      expect(c.downloadState.value.phase, UpdatePhase.ready);
      expect(c.downloadState.value.packagePath, isNotNull);

      // 模拟首次未授予未知来源安装权限：保留 packagePath，进入 manual 态。
      bridge.nextInstallResult = const InstallLaunchResult(
        InstallLaunchStatus.permissionDenied,
      );
      final denied = await c.installReady();
      expect(denied.status, InstallLaunchStatus.permissionDenied);
      expect(c.downloadState.value.phase, UpdatePhase.manual);
      expect(
        c.downloadState.value.manualReason,
        UpdateManualReason.installPermissionDenied,
      );
      expect(c.downloadState.value.packagePath, isNotNull);

      // 用户授权后再次点击安装，无需重新下载。
      bridge.nextInstallResult = const InstallLaunchResult(
        InstallLaunchStatus.launched,
      );
      final launched = await c.installReady();
      expect(launched.status, InstallLaunchStatus.launched);
      expect(bridge.installedPaths.last, c.downloadState.value.packagePath);
      expect(c.downloadState.value.phase, UpdatePhase.ready);
    });

    test('iOS update flow opens external release page instead of downloading APK', () async {
      final bridge = _FakePlatformBridge(
        const AppRuntimeInfo(version: '0.0.1', os: 'ios', arch: 'arm64'),
      );
      final c = Get.put(
        UpdateController(
          service: createService(),
          platformBridge: bridge,
          enableAutoCheck: false,
          onPresentUpdate: (_) {},
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final update = await c.checkNow();
      expect(update, isNotNull);
      expect(update!.asset, isNull);
      expect(c.canInstallInApp(update), isFalse);

      await c.openReleasePage(update);
      expect(bridge.openedUrls, [
        'https://github.com/lantongxue/winssh-mobile/releases/tag/v0.0.2',
      ]);
    });
  });

  group('AboutPage & UpdateSheet widgets', () {
    Widget wrapPage(Widget child, {VisualStyle style = VisualStyle.classic}) {
      SettingsController.visualStyle.value = style;
      return GetMaterialApp(
        theme: buildAppTheme(Brightness.light, style: style),
        darkTheme: buildAppTheme(Brightness.dark, style: style),
        translations: AppTranslations(),
        locale: const Locale('zh'),
        fallbackLocale: const Locale('en'),
        home: MiuixThemeBridge(child: child),
      );
    }

    testWidgets('AboutPage renders real version, auto-check switch, and manual check sheet (Android)', (
      tester,
    ) async {
      final bridge = _FakePlatformBridge(
        const AppRuntimeInfo(
          version: '0.0.1',
          os: 'android',
          arch: 'arm64',
          supportedAbis: ['arm64-v8a'],
        ),
      );
      final c = Get.put(
        UpdateController(
          service: createService(),
          platformBridge: bridge,
          enableAutoCheck: false,
        ),
      );
      await c.initialize();

      await tester.pumpWidget(wrapPage(const AboutPage()));
      await tester.pumpAndSettle();

      expect(find.text('版本 v0.0.1'), findsOneWidget);
      expect(find.text('软件更新'), findsOneWidget);
      expect(find.text('启动时检查更新'), findsOneWidget);
      expect(find.text('检查更新'), findsOneWidget);
      expect(
        find.text('https://github.com/lantongxue/winssh-mobile/issues'),
        findsOneWidget,
      );

      await tester.tap(find.text('反馈'));
      await tester.pump();
      expect(bridge.openedUrls, [
        'https://github.com/lantongxue/winssh-mobile/issues',
      ]);

      await tester.tap(find.text('检查更新'));
      await tester.pump();
      for (var i = 0; i < 20 && c.checking.value; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(checkHits, 1);
      expect(c.availableUpdate.value?.version, '0.0.2');
      expect(find.text('发现新版本'), findsOneWidget);
      expect(find.text('自动更新支持'), findsOneWidget);
      expect(find.widgetWithText(AppButton, '下载更新'), findsOneWidget);

      // 点击「跳过此版本」关闭弹层并落库。
      await tester.tap(find.widgetWithText(AppButton, '跳过此版本'));
      await tester.pumpAndSettle();
      expect(c.skippedVersion.value, '0.0.2');
    });

    testWidgets('iOS UpdateSheet shows release page button and opens URL', (
      tester,
    ) async {
      final bridge = _FakePlatformBridge(
        const AppRuntimeInfo(version: '0.0.1', os: 'ios', arch: 'arm64'),
      );
      final c = Get.put(
        UpdateController(
          service: createService(),
          platformBridge: bridge,
          enableAutoCheck: false,
        ),
      );
      await c.initialize();

      await tester.pumpWidget(
        wrapPage(
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: AppButton(
                  label: 'Open',
                  onPressed: () => showUpdateSheet(
                    context,
                    const AvailableUpdate(
                      version: '0.0.2',
                      notes: '## v0.0.2\n- iOS release note',
                      publishedAt: '2026-12-24T08:00:00Z',
                      releaseUrl:
                          'https://github.com/lantongxue/winssh-mobile/releases/tag/v0.0.2',
                    ),
                  ),
                ),
              ),
            ),
          ),
          style: VisualStyle.miuix,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('发现新版本'), findsOneWidget);
      expect(find.widgetWithText(AppButton, '打开发布页'), findsOneWidget);
      expect(find.widgetWithText(AppButton, '下载更新'), findsNothing);

      await tester.tap(find.widgetWithText(AppButton, '打开发布页'));
      await tester.pump();
      expect(bridge.openedUrls, [
        'https://github.com/lantongxue/winssh-mobile/releases/tag/v0.0.2',
      ]);
    });
  });
}

class _RealHttpOverrides extends HttpOverrides {}

class _FakePlatformBridge implements UpdatePlatformBridge {
  _FakePlatformBridge(this.info);

  final AppRuntimeInfo info;
  final List<String> installedPaths = [];
  final List<String> openedUrls = [];
  InstallLaunchResult nextInstallResult = const InstallLaunchResult(
    InstallLaunchStatus.launched,
  );

  @override
  Future<AppRuntimeInfo> getAppInfo() async => info;

  @override
  Future<InstallLaunchResult> installApk(String filePath) async {
    installedPaths.add(filePath);
    return nextInstallResult;
  }

  @override
  Future<bool> openUrl(String url) async {
    openedUrls.add(url);
    return true;
  }
}
