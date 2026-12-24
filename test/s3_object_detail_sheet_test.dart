import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/domain/enums.dart';
import 'package:winssh/domain/models.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/dart_engine.dart';
import 'package:winssh/engine/file_store_base.dart';
import 'package:winssh/features/s3/s3_object_detail_sheet.dart';
import 'package:winssh/features/s3/s3_page.dart';
import 'package:winssh/l10n/translations.dart';
import 'package:winssh/state/downloads_controller.dart';
import 'package:winssh/state/hosts_controller.dart';
import 'package:winssh/state/sessions_controller.dart';
import 'package:winssh/state/settings_controller.dart';
import 'package:winssh/state/transfers_controller.dart';
import 'package:winssh/ui/sheet.dart';
import 'package:winssh/ui/style.dart';
import 'package:winssh/ui/theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late DartEngineApi native;
  String? lastClipboard;

  setUp(() async {
    await initializeDateFormatting('zh_CN');
    await initializeDateFormatting('en_US');
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('s3_detail_sheet_test_');
    native = DartEngineApi.forTest(dbPath: '${tempDir.path}/test.db');
    Engine.register(native);
    Get.testMode = true;
    lastClipboard = null;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map<dynamic, dynamic>;
            lastClipboard = args['text'] as String?;
          }
          return null;
        });

    await native.hosts.create(
      const HostRow(
        id: 's3-signed',
        name: 'Aliyun OSS',
        user: 'LTAI5tKey',
        password: 'SecretValue',
        hostname: 'https://oss-cn-hangzhou.aliyuncs.com',
        port: 0,
        kind: 's3',
        s3Settings: S3Settings(
          preset: 'aliyun',
          bucket: 'prod-assets',
          addressing: S3Addressing.virtualHost,
        ),
      ),
    );
    await native.hosts.create(
      const HostRow(
        id: 's3-anon',
        name: 'Public Mirror',
        user: '',
        password: '',
        hostname: 'https://open.r2.cloudflarestorage.com',
        port: 0,
        kind: 's3',
        s3Settings: S3Settings(preset: 'custom', bucket: 'prod-assets'),
      ),
    );

    final settings = Get.put(SettingsController());
    await settings.load();
    final hosts = Get.put(HostsController());
    await hosts.load();
    Get.put(SessionsController());
    Get.put(TransfersController());
    Get.put(DownloadsController(store: MemoryFileStore()));
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    Get.reset();
    try {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    } on FileSystemException {
      // best-effort cleanup
    }
  });

  S3Entry sampleEntry() => S3Entry(
    name: 'app.apk',
    path: '/releases/v2.4/app.apk',
    bucket: 'prod-assets',
    key: 'releases/v2.4/app.apk',
    kind: S3EntryKind.file,
    size: 4096,
    modified: DateTime(2026, 12, 23, 21, 28, 18),
    etag: '9a4f8c2e1b0d',
    contentType: 'application/vnd.android.package-archive',
    storageClass: 'STANDARD',
  );

  Widget wrapApp(VisualStyle style, Brightness brightness, Widget home) {
    Widget child = GetMaterialApp(
      translations: AppTranslations(),
      locale: const Locale('zh', 'CN'),
      fallbackLocale: const Locale('zh', 'CN'),
      theme: buildAppTheme(brightness, style: style),
      home: home,
    );
    if (style == VisualStyle.miuix) {
      child = MiuixThemeBridge(child: child);
    } else if (style == VisualStyle.forui) {
      child = ForuiThemeBridge.root(brightness: brightness, child: child);
    }
    return child;
  }

  testWidgets(
    'Compact hybrid sheet renders across Miuix / Classic / Forui with 1-tap quick copy & expiry sync',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final style in VisualStyle.values) {
        final tag = 'compact_${style.name}';
        final ctrl = Get.put(
          S3Controller(initialHostId: 's3-signed'),
          tag: tag,
        );
        final entry = sampleEntry();

        await tester.pumpWidget(
          wrapApp(
            style,
            Brightness.dark,
            Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: TextButton(
                    onPressed: () => showAppSheet<void>(
                      ctx,
                      maxWidth: 640,
                      maxHeightFraction: 0.90,
                      contentPadding: EdgeInsets.zero,
                      child: S3ObjectDetailSheet(
                        controller: ctrl,
                        entry: entry,
                        visualTypeOf: S3Page.visualTypeOf,
                        onDownload: () {},
                        onRename: () {},
                        onDelete: () {},
                      ),
                    ),
                    child: const Text('OPEN'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('OPEN'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull, reason: 'style=$style');
        expect(find.text('app.apk'), findsOneWidget);
        expect(find.text('prod-assets'), findsOneWidget);
        expect(find.text('STANDARD'), findsOneWidget);
        expect(find.text('临时外链 · 1 小时有效'), findsOneWidget);
        expect(find.text('一键复制'), findsOneWidget);

        // 1-Tap Quick Copy copies presigned URL without leaving Object Info tab
        await tester.tap(find.text('一键复制'));
        await tester.pump();
        expect(lastClipboard, contains('X-Amz-Expires=3600'));
        expect(find.text('已复制'), findsOneWidget);
        expect(find.text('releases/v2.4/app.apk'), findsOneWidget);
        // Drain transient copied timer & toast timer cleanly
        await tester.pump(const Duration(milliseconds: 2600));

        // Tap quick strip -> switches to Share tab, change expiry to 24h -> syncs back
        await tester.tap(find.text('临时外链 · 1 小时有效'));
        await tester.pumpAndSettle();
        expect(find.textContaining('X-Amz-Expires=3600'), findsOneWidget);

        await tester.tap(find.text('24 小时'));
        await tester.pumpAndSettle();
        expect(find.textContaining('X-Amz-Expires=86400'), findsOneWidget);
        expect(find.text('临时分享 · 24h'), findsOneWidget);

        await tester.tap(find.text('对象信息'));
        await tester.pumpAndSettle();
        expect(find.text('临时外链 · 24 小时有效'), findsOneWidget);

        // Pop sheet
        Navigator.of(
          tester.element(find.byType(S3ObjectDetailSheet)),
          rootNavigator: true,
        ).pop();
        await tester.pumpAndSettle();
        Get.delete<S3Controller>(tag: tag);
      }
    },
  );

  testWidgets(
    'Tablet 2-column inspector renders across all 3 visual styles without overflow or redundant quick strip',
    (tester) async {
      tester.view.physicalSize = const Size(1264, 681);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final style in VisualStyle.values) {
        final tag = 'tablet_${style.name}';
        final ctrl = Get.put(
          S3Controller(initialHostId: 's3-signed'),
          tag: tag,
        );
        final entry = sampleEntry();

        await tester.pumpWidget(
          wrapApp(
            style,
            Brightness.light,
            Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: TextButton(
                    onPressed: () => showAppSheet<void>(
                      ctx,
                      maxWidth: 640,
                      maxHeightFraction: 0.90,
                      contentPadding: EdgeInsets.zero,
                      child: S3ObjectDetailSheet(
                        controller: ctrl,
                        entry: entry,
                        visualTypeOf: S3Page.visualTypeOf,
                        onDownload: () {},
                        onRename: () {},
                        onDelete: () {},
                      ),
                    ),
                    child: const Text('OPEN'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('OPEN'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull, reason: 'tablet style=$style');
        expect(find.text('临时分享链接'), findsOneWidget);
        expect(find.text('一键复制'), findsNothing);
        expect(find.text('下载'), findsOneWidget);
        expect(find.text('重命名'), findsOneWidget);
        expect(find.text('删除'), findsOneWidget);

        final cardRect = tester.getRect(
          find.byKey(const ValueKey('app_sheet_card')),
        );
        expect(cardRect.width, lessThanOrEqualTo(640.5));
        expect(cardRect.bottom, lessThan(681));

        Navigator.of(
          tester.element(find.byType(S3ObjectDetailSheet)),
          rootNavigator: true,
        ).pop();
        await tester.pumpAndSettle();
        Get.delete<S3Controller>(tag: tag);
      }
    },
  );

  testWidgets('Anonymous S3 host degrades quick strip & share tab cleanly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ctrl = Get.put(S3Controller(initialHostId: 's3-anon'), tag: 'anon');
    final entry = sampleEntry();

    await tester.pumpWidget(
      wrapApp(
        VisualStyle.miuix,
        Brightness.dark,
        Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: TextButton(
                onPressed: () => showAppSheet<void>(
                  ctx,
                  maxWidth: 640,
                  maxHeightFraction: 0.90,
                  contentPadding: EdgeInsets.zero,
                  child: S3ObjectDetailSheet(
                    controller: ctrl,
                    entry: entry,
                    visualTypeOf: S3Page.visualTypeOf,
                    onDownload: () {},
                    onRename: () {},
                    onDelete: () {},
                  ),
                ),
                child: const Text('OPEN'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('匿名连接暂不支持临时外链'), findsOneWidget);
    expect(find.text('一键复制'), findsNothing);

    await tester.tap(find.text('匿名连接暂不支持临时外链'));
    await tester.pumpAndSettle();
    expect(find.text('匿名连接不支持签发临时链接'), findsOneWidget);
    expect(find.textContaining('X-Amz-Signature'), findsNothing);

    Navigator.of(
      tester.element(find.byType(S3ObjectDetailSheet)),
      rootNavigator: true,
    ).pop();
    await tester.pumpAndSettle();
    Get.delete<S3Controller>(tag: 'anon');
  });

  testWidgets('initialTab: share opens directly on Share Link tab', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ctrl = Get.put(
      S3Controller(initialHostId: 's3-signed'),
      tag: 'initial_share',
    );
    final entry = sampleEntry();

    await tester.pumpWidget(
      wrapApp(
        VisualStyle.miuix,
        Brightness.light,
        Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: TextButton(
                onPressed: () => showAppSheet<void>(
                  ctx,
                  maxWidth: 640,
                  maxHeightFraction: 0.90,
                  contentPadding: EdgeInsets.zero,
                  child: S3ObjectDetailSheet(
                    controller: ctrl,
                    entry: entry,
                    initialTab: S3ObjectDetailTab.share,
                    visualTypeOf: S3Page.visualTypeOf,
                    onDownload: () {},
                    onRename: () {},
                    onDelete: () {},
                  ),
                ),
                child: const Text('OPEN_SHARE'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('OPEN_SHARE'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('SigV4 预签名'), findsOneWidget);
    expect(find.textContaining('X-Amz-Expires=3600'), findsOneWidget);
    expect(find.text('复制临时链接'), findsOneWidget);
    expect(find.text('系统分享'), findsOneWidget);

    Navigator.of(
      tester.element(find.byType(S3ObjectDetailSheet)),
      rootNavigator: true,
    ).pop();
    await tester.pumpAndSettle();
    Get.delete<S3Controller>(tag: 'initial_share');
  });
}
