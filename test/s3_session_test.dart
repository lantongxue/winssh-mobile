import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/domain/enums.dart';
import 'package:winssh/domain/models.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/dart_engine.dart';
import 'package:winssh/engine/file_store_base.dart';
import 'package:winssh/features/hosts/host_browser.dart';
import 'package:winssh/features/s3/s3_page.dart';
import 'package:winssh/features/sessions/sessions_page.dart';
import 'package:winssh/l10n/translations.dart';
import 'package:winssh/routes.dart';
import 'package:winssh/shell/shell_controller.dart';
import 'package:winssh/state/downloads_controller.dart';
import 'package:winssh/state/hosts_controller.dart';
import 'package:winssh/state/sessions_controller.dart';
import 'package:winssh/state/settings_controller.dart';
import 'package:winssh/state/transfers_controller.dart';
import 'package:winssh/ui/style.dart';
import 'package:winssh/ui/theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late DartEngineApi native;

  setUp(() async {
    await initializeDateFormatting('zh_CN');
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('s3_session_test_');
    native = DartEngineApi.forTest(dbPath: '${tempDir.path}/test.db');
    Engine.register(native);
    Get.testMode = true;
    await native.hosts.create(
      const HostRow(
        id: 's3-deep',
        name: 'OSS Deep',
        user: 'AK',
        password: 'SK',
        hostname: 'https://oss-cn-hangzhou.aliyuncs.com',
        port: 0,
        kind: 's3',
        s3Settings: S3Settings(
          preset: 'aliyun',
          bucket: '',
          addressing: S3Addressing.virtualHost,
        ),
      ),
    );
    await native.hosts.create(
      const HostRow(
        id: 's3-fixed',
        name: 'Fixed Bucket',
        user: 'AK',
        password: 'SK',
        hostname: 'https://s3.us-east-1.amazonaws.com',
        port: 0,
        kind: 's3',
        s3Settings: S3Settings(preset: 'aws', bucket: 'prod-assets'),
      ),
    );
  });

  tearDown(() async {
    Get.reset();
    try {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    } on FileSystemException {
      // best-effort
    }
  });

  Future<void> initControllers() async {
    final settings = Get.put(SettingsController());
    await settings.load();
    final hosts = Get.put(HostsController());
    await hosts.load();
    Get.put(SessionsController());
    Get.put(TransfersController());
    Get.put(DownloadsController(store: MemoryFileStore()));
    Get.put(ShellController());
  }

  test('SessionsController S3 持久会话：复用深路径、多会话隔离、生命周期安全与删除主机清理', () async {
    await initControllers();
    final hosts = Get.find<HostsController>();
    final sessions = Get.find<SessionsController>();
    final rootHost = hosts.byId('s3-deep')!;
    final fixedHost = hosts.byId('s3-fixed')!;

    // 1. 打开并进入深路径
    final s1 = sessions.openS3(rootHost);
    expect(s1.isS3, isTrue);
    expect(sessions.activeCount, 1);
    expect(sessions.hasActiveSessionForHost('s3-deep'), isTrue);

    s1.s3Path.value = '/prod-assets/releases/v2.4';
    expect(s1.s3DisplayPath, '/prod-assets/releases/v2.4');

    // 2. 再次 openS3（默认 createNew: false）复用原会话，深路径不丢失
    final reused = sessions.openS3(rootHost);
    expect(reused.id, s1.id);
    expect(reused.s3Path.value, '/prod-assets/releases/v2.4');

    // 3. createNew: true 创建第二条独立会话
    final s2 = sessions.openS3(rootHost, createNew: true);
    expect(s2.id, isNot(s1.id));
    expect(s2.s3Path.value, '/');
    expect(sessions.activeCount, 2);

    // 4. 固定桶会话 s3DisplayPath 自动附带桶名
    final fixedSess = sessions.openS3(fixedHost, initialPath: '/releases/v2.4');
    expect(fixedSess.s3DisplayPath, '/prod-assets/releases/v2.4');

    // 5. 前后台恢复探活跳过 S3，不会抛空指针异常
    sessions.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(s1.state.value, SessionState.ready);

    // 6. 删除主机自动关闭关联的 S3 会话
    await hosts.remove('s3-deep');
    expect(sessions.entries.where((e) => e.host.id == 's3-deep'), isEmpty);
    expect(sessions.entries.map((e) => e.id).toList(), [fixedSess.id]);
  });

  test('S3Controller 离开销毁后重进瞬间恢复深路径、排序、过滤与目录缓存', () async {
    await initControllers();
    final sessions = Get.find<SessionsController>();

    final c1 = Get.put(S3Controller(initialHostId: 's3-deep'), tag: 'first');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(sessions.entries, hasLength(1));
    final sessionId = c1.sessionEntry!.id;

    // 逐级进入 /prod-assets/releases/v2.4 并改排序/筛选
    c1.enter(c1.entries.firstWhere((e) => e.name == 'prod-assets'));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    c1.enter(c1.entries.firstWhere((e) => e.name == 'releases'));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    c1.enter(c1.entries.firstWhere((e) => e.name == 'v2.4'));
    await Future<void>.delayed(const Duration(milliseconds: 50));

    c1.setSort(S3Sort.size);
    c1.setFilter('app');
    expect(c1.path.value, '/prod-assets/releases/v2.4');
    expect(c1.entries.map((e) => e.name).toSet(), {'manifest.json', 'app.apk'});

    // 模拟返回离开页面：删除 S3Controller，但会话留在 SessionsController 中
    Get.delete<S3Controller>(tag: 'first');
    expect(sessions.entries, hasLength(1));
    expect(sessions.byId(sessionId)!.s3Path.value, '/prod-assets/releases/v2.4');

    // 重建 S3Controller 绑定同一会话：首帧同步恢复路径、排序、筛选与缓存条目
    final c2 = Get.put(
      S3Controller(initialSessionId: sessionId, initialHostId: 's3-deep'),
      tag: 'second',
    );
    expect(c2.path.value, '/prod-assets/releases/v2.4');
    expect(c2.sort.value, S3Sort.size);
    expect(c2.filterQuery.value, 'app');
    expect(c2.searchOpen.value, isTrue);
    expect(c2.loading.value, isFalse);
    expect(c2.entries.map((e) => e.name).toSet(), {'manifest.json', 'app.apk'});
    Get.delete<S3Controller>(tag: 'second');
  });

  testWidgets('S3Page + SessionsPage + HostBrowser 端到端：深路径留在会话、一键回跳与关闭', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await initControllers();
    final shell = Get.find<ShellController>();
    final sessions = Get.find<SessionsController>();

    Widget buildHostNav() => Navigator(
      key: Get.nestedKey(NavIds.hosts),
      initialRoute: Routes.hosts,
      onGenerateRoute: (settings) {
        final Widget page = switch (settings.name) {
          Routes.s3 => const S3Page(),
          Routes.sessions => const SessionsPage(),
          _ => Scaffold(body: SafeArea(child: HostBrowser())),
        };
        return GetPageRoute(settings: settings, page: () => page);
      },
    );

    await tester.pumpWidget(
      GetMaterialApp(
        translations: AppTranslations(),
        locale: const Locale('zh', 'CN'),
        fallbackLocale: const Locale('zh', 'CN'),
        theme: buildAppTheme(Brightness.light, style: VisualStyle.classic),
        home: buildHostNav(),
      ),
    );
    await tester.pumpAndSettle();

    // 1. 点击 S3 主机进入深层目录 /prod-assets/releases/v2.4
    await tester.tap(find.text('OSS Deep'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('prod-assets'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('releases/'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('v2.4/'));
    await tester.pumpAndSettle();

    expect(find.text('manifest.json'), findsOneWidget);
    expect(find.text('app.apk'), findsOneWidget);
    expect(sessions.activeCount, 1);

    // 2. 点击左上角返回回到主机页 -> 活跃会话条显示 S3 深路径
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    expect(find.text('运行中会话'), findsOneWidget);
    expect(find.textContaining('/prod-assets/releases/v2.4'), findsOneWidget);

    // 3. 进入会话页 -> 展示 S3 会话卡与路径预览，且无 SFTP/断开按钮
    shell.push(Routes.sessions);
    await tester.pumpAndSettle();

    expect(find.text('OSS Deep'), findsOneWidget);
    expect(find.text('/prod-assets/releases/v2.4'), findsOneWidget);
    expect(find.text('2 项'), findsOneWidget);
    expect(find.byTooltip('打开 SFTP'), findsNothing);
    expect(find.byTooltip('断开'), findsNothing);

    // 4. 点击 S3 会话卡 -> 直接回到 /prod-assets/releases/v2.4 现场
    await tester.tap(find.text('/prod-assets/releases/v2.4'));
    await tester.pumpAndSettle();

    expect(find.text('manifest.json'), findsOneWidget);
    expect(find.text('app.apk'), findsOneWidget);

    // 5. 返回会话页关闭该 S3 会话 -> 会话列表清空
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('关闭会话'));
    await tester.pumpAndSettle();

    expect(sessions.entries, isEmpty);
    expect(find.text('没有进行中的会话'), findsOneWidget);

    // 6. 重新打开该 S3 主机回到桶列表根目录
    shell.openS3('s3-deep');
    await tester.pumpAndSettle();
    expect(find.text('prod-assets'), findsOneWidget);
    expect(find.text('winssh-backups'), findsOneWidget);
    expect(sessions.entries, hasLength(1));
    expect(sessions.entries.first.s3Path.value, '/');
    expect(tester.takeException(), isNull);
  });
}
