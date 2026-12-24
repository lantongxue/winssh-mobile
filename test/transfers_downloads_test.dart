import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/file_store_base.dart';
import 'package:winssh/features/settings/downloads_page.dart';
import 'package:winssh/features/transfers/transfers_page.dart';
import 'package:winssh/l10n/translations.dart';
import 'package:winssh/shell/shell_controller.dart';
import 'package:winssh/state/downloads_controller.dart';
import 'package:winssh/state/transfers_controller.dart';
import 'package:winssh/ui/button.dart';
import 'package:winssh/ui/style.dart';
import 'package:winssh/ui/theme.dart';
import 'package:winssh/ui/toggle.dart';

class _FakeTransfersApi implements TransfersApi {
  final _ctrl = StreamController<TransferProgress>.broadcast();
  final List<TransferProgress> items = [];

  void emit(TransferProgress p) {
    final idx = items.indexWhere((e) => e.id == p.id);
    if (idx >= 0) {
      items[idx] = p;
    } else {
      items.add(p);
    }
    _ctrl.add(p);
  }

  void dispose() => _ctrl.close();

  @override
  Stream<TransferProgress> get onProgress => _ctrl.stream;

  @override
  Future<List<TransferProgress>> list() async => List.of(items);

  @override
  void cancel(String transferId) {}

  @override
  void clearFinished() {
    items.removeWhere(
      (t) =>
          t.state == TransferState.done ||
          t.state == TransferState.failed ||
          t.state == TransferState.cancelled,
    );
  }

  @override
  void remove(String transferId) {
    items.removeWhere((t) => t.id == transferId);
  }

  @override
  Future<String> retry(String transferId) async => transferId;

  @override
  Future<String> download(
    String sessionId,
    String remotePath,
    String localPath,
  ) async => 't1';

  @override
  Future<String> s3Download(
    HostRow host,
    String panelPath,
    String localPath, {
    int totalSize = 0,
  }) async => 't1';

  @override
  Future<String> s3Upload(
    HostRow host,
    String panelPath,
    int totalSize,
    Stream<Uint8List> data,
  ) async => 't1';

  @override
  Future<String> webdavDownload(
    HostRow host,
    String panelPath,
    String localPath, {
    int totalSize = 0,
  }) async => 't1';

  @override
  Future<String> webdavUpload(
    HostRow host,
    String panelPath,
    int totalSize,
    Stream<Uint8List> data,
  ) async => 't1';

  @override
  void uploadAbort(String stageId) {}

  @override
  Future<void> uploadChunk(String stageId, String dataBase64) async {}

  @override
  Future<String> uploadCommit(String stageId) async => 't1';

  @override
  Future<String> uploadStage(
    String sessionId,
    String remotePath,
    int totalSize,
  ) async => 's1';
}

class _TestEngine implements EngineApi {
  _TestEngine(this._transfers);

  final TransfersApi _transfers;

  @override
  TransfersApi get transfers => _transfers;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _wrapPage(
  Widget child, {
  VisualStyle style = VisualStyle.classic,
  Locale locale = const Locale('zh', 'CN'),
}) {
  final app = GetMaterialApp(
    translations: AppTranslations(),
    locale: locale,
    fallbackLocale: const Locale('zh', 'CN'),
    theme: buildAppTheme(Brightness.light, style: style),
    home: child,
  );
  if (style == VisualStyle.glass) {
    return LiquidGlassWidgets.wrap(
      theme: buildGlassTheme(),
      brightnessResolver: Theme.maybeBrightnessOf,
      child: app,
    );
  }
  return app;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('IoFileStore', () {
    late Directory tempDir;
    late IoFileStore store;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('winssh_downloads_test_');
      store = IoFileStore(rootDirProvider: () async => tempDir);
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('downloadsRootPath / 重名冲突递增 / listDownloads 正确解析 hostId 与中文名', () async {
      expect(await store.downloadsRootPath(), tempDir.path);

      final p1 = await store.downloadPath('oss-prod', '账单 100%#1.csv');
      await store.writeBytes(p1, [1, 2, 3, 4]);

      final p2 = await store.downloadPath('oss-prod', '账单 100%#1.csv');
      expect(p2, endsWith('账单 100%#1 (1).csv'));
      await store.writeBytes(p2, [5, 6]);

      final list = await store.listDownloads();
      expect(list, hasLength(2));
      expect(list.map((f) => f.hostId).toSet(), {'oss-prod'});
      expect(
        list.map((f) => f.name).toSet(),
        {'账单 100%#1.csv', '账单 100%#1 (1).csv'},
      );
      expect(await store.totalDownloadSize(), 6);
    });
  });

  group('DownloadsController', () {
    late _FakeTransfersApi fakeTransfers;
    late MemoryFileStore memStore;

    setUp(() {
      Get.testMode = true;
      fakeTransfers = _FakeTransfersApi();
      memStore = MemoryFileStore();
      Engine.register(_TestEngine(fakeTransfers));
    });

    tearDown(() {
      fakeTransfers.dispose();
      Get.reset();
    });

    test('下载任务完成事件自动刷新已下载文件列表与 downloadsDir', () async {
      final controller = Get.put(DownloadsController(store: memStore));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(controller.downloadsDir.value, '/downloads');
      expect(controller.files, isEmpty);

      final localPath = await memStore.downloadPath('oss-1', 'bill.csv');
      await memStore.writeBytes(localPath, List<int>.filled(1024, 7));

      fakeTransfers.emit(
        TransferProgress(
          id: 'dl-1',
          direction: TransferDirection.down,
          protocol: TransferProtocol.s3,
          sessionId: 's3:oss-1',
          remotePath: '/bill737320/bill.csv',
          localPath: localPath,
          done: 1024,
          total: 1024,
          bytesPerSec: 1024,
          state: TransferState.done,
          hostLabel: 'OSS · bill737320',
          createdAt: DateTime.now(),
        ),
      );

      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(controller.files, hasLength(1));
      expect(controller.files.first.name, 'bill.csv');
      expect(controller.totalSize.value, 1024);
    });
  });

  group('TransfersPage & DownloadsPage UI', () {
    late _FakeTransfersApi fakeTransfers;
    late MemoryFileStore memStore;
    String? copiedClipboard;

    setUp(() {
      Get.testMode = true;
      copiedClipboard = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              copiedClipboard = (call.arguments as Map)['text'] as String?;
            }
            return null;
          });
      fakeTransfers = _FakeTransfersApi();
      memStore = MemoryFileStore();
      Engine.register(_TestEngine(fakeTransfers));
      Get.put(ShellController());
      Get.put(DownloadsController(store: memStore));
      Get.put(TransfersController());
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
      fakeTransfers.dispose();
      Get.reset();
    });

    testWidgets('单条已完成下载仅显示「已完成 · 1」，不出现「异常/失败」，展示并可复制落盘路径（平板 1264×681）', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1264, 681);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const savedPath =
          r'C:\Users\kali\Downloads\WinSSH\oss-1\5893758889737320_MultiLayerBillingItemMonthly_20251128_0001_1';
      fakeTransfers.emit(
        TransferProgress(
          id: 'dl-542m',
          direction: TransferDirection.down,
          protocol: TransferProtocol.s3,
          sessionId: 's3:oss-1',
          remotePath:
              '/bill737320/5893758889737320_MultiLayerBillingItemMonthly_20251128_0001_1',
          localPath: savedPath,
          done: 542 * 1024 * 1024,
          total: 542 * 1024 * 1024,
          bytesPerSec: 0,
          state: TransferState.done,
          hostLabel: 'OSS · bill737320',
          createdAt: DateTime.now(),
        ),
      );

      await tester.pumpWidget(_wrapPage(const TransfersPage()));
      await tester.pumpAndSettle();

      expect(find.text('已完成 · 1'), findsOneWidget);
      expect(find.textContaining('异常'), findsNothing);
      expect(find.textContaining('失败'), findsNothing);
      expect(find.text('已完成 · 542 MB'), findsOneWidget);
      expect(find.text(savedPath), findsOneWidget);
      expect(find.text('已下载'), findsOneWidget);

      // 点击保存路径条应将完整本地路径写入剪贴板。
      await tester.tap(find.text(savedPath));
      await tester.pump();
      expect(copiedClipboard, savedPath);
    });

    testWidgets('混合状态拆分为 进行中 / 失败 / 已完成 / 已取消 四个独立分组且手机窄屏 390×844 无溢出', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime.now();
      fakeTransfers
        ..emit(
          TransferProgress(
            id: 't-run',
            direction: TransferDirection.down,
            protocol: TransferProtocol.s3,
            sessionId: 's3:oss-1',
            remotePath: '/b/active.bin',
            localPath: '/downloads/oss-1/active.bin',
            done: 50,
            total: 100,
            bytesPerSec: 10,
            state: TransferState.running,
            hostLabel: 'OSS · b',
            createdAt: now,
          ),
        )
        ..emit(
          TransferProgress(
            id: 't-fail',
            direction: TransferDirection.down,
            protocol: TransferProtocol.s3,
            sessionId: 's3:oss-1',
            remotePath: '/b/broken.bin',
            localPath: '/downloads/oss-1/broken.bin',
            done: 0,
            total: 100,
            bytesPerSec: 0,
            state: TransferState.failed,
            error: 'AccessDenied',
            hostLabel: 'OSS · b',
            createdAt: now,
          ),
        )
        ..emit(
          TransferProgress(
            id: 't-done',
            direction: TransferDirection.down,
            protocol: TransferProtocol.s3,
            sessionId: 's3:oss-1',
            remotePath: '/b/very_long_completed_billing_report_20251128_0001.csv',
            localPath:
                '/downloads/oss-1/very_long_completed_billing_report_20251128_0001.csv',
            done: 2048,
            total: 2048,
            bytesPerSec: 0,
            state: TransferState.done,
            hostLabel: 'OSS · b',
            createdAt: now,
          ),
        )
        ..emit(
          TransferProgress(
            id: 't-cancel',
            direction: TransferDirection.up,
            protocol: TransferProtocol.sftp,
            sessionId: 'sess-1',
            remotePath: '/tmp/stopped.tar',
            localPath: '/tmp/stopped.tar',
            done: 10,
            total: 100,
            bytesPerSec: 0,
            state: TransferState.cancelled,
            hostLabel: 'prod-1',
            createdAt: now,
          ),
        );

      await tester.pumpWidget(_wrapPage(const TransfersPage()));
      await tester.pumpAndSettle();

      expect(find.text('进行中 · 1'), findsOneWidget);
      expect(find.text('失败 · 1'), findsOneWidget);
      expect(find.text('已完成 · 1'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(find.text('已取消 · 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('DownloadsPage 展示下载目录路径与已下载文件明细且支持复制路径（Classic 与 Glass 双风格无溢出）', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final path = await memStore.downloadPath('oss-1', 'monthly_bill.csv');
      await memStore.writeBytes(path, List<int>.filled(4096, 1));

      for (final style in [VisualStyle.classic, VisualStyle.glass]) {
        await tester.pumpWidget(_wrapPage(const DownloadsPage(), style: style));
        await tester.pumpAndSettle();

        expect(find.text('下载目录:'), findsOneWidget);
        expect(find.text('/downloads'), findsOneWidget);
        expect(find.text('monthly_bill.csv'), findsOneWidget);
        expect(find.text(path), findsOneWidget);

        await tester.tap(find.text(path));
        await tester.pump();
        expect(copiedClipboard, path);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('删除单条已下载记录：默认保留本地文件，勾选后连带删除本地文件', (tester) async {
      tester.view.physicalSize = const Size(1264, 681);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final pathKeep = await memStore.downloadPath('oss-1', 'keep_me.csv');
      final pathDrop = await memStore.downloadPath('oss-1', 'drop_me.csv');
      await memStore.writeBytes(pathKeep, List<int>.filled(2048, 1));
      await memStore.writeBytes(pathDrop, List<int>.filled(4096, 2));
      await Get.find<DownloadsController>().load();

      final now = DateTime.now();
      fakeTransfers
        ..emit(
          TransferProgress(
            id: 'dl-keep',
            direction: TransferDirection.down,
            protocol: TransferProtocol.s3,
            sessionId: 's3:oss-1',
            remotePath: '/b/keep_me.csv',
            localPath: pathKeep,
            done: 2048,
            total: 2048,
            bytesPerSec: 0,
            state: TransferState.done,
            hostLabel: 'OSS · b',
            createdAt: now.add(const Duration(seconds: 2)),
          ),
        )
        ..emit(
          TransferProgress(
            id: 'dl-drop',
            direction: TransferDirection.down,
            protocol: TransferProtocol.s3,
            sessionId: 's3:oss-1',
            remotePath: '/b/drop_me.csv',
            localPath: pathDrop,
            done: 4096,
            total: 4096,
            bytesPerSec: 0,
            state: TransferState.done,
            hostLabel: 'OSS · b',
            createdAt: now,
          ),
        );

      await tester.pumpWidget(_wrapPage(const TransfersPage()));
      await tester.pumpAndSettle();

      // 1) 删除第一条（keep_me.csv），不勾选「同时删除已下载的本地文件」→ 记录删掉，本地文件保留。
      await tester.tap(find.byTooltip('删除记录').first);
      await tester.pumpAndSettle();

      expect(find.text('删除传输记录'), findsOneWidget);
      expect(find.textContaining('同时删除已下载的本地文件'), findsOneWidget);
      await tester.tap(find.widgetWithText(AppButton, '删除'));
      await tester.pumpAndSettle();

      expect(Get.find<TransfersController>().tasks, hasLength(1));
      expect((await memStore.listDownloads()).map((f) => f.name), contains('keep_me.csv'));

      // 2) 删除第二条（drop_me.csv），勾选「同时删除已下载的本地文件」→ 记录与本地文件同步删除。
      await tester.tap(find.byTooltip('删除记录').first);
      await tester.pumpAndSettle();

      await tester.tap(find.byType(AppCheckboxLabel));
      await tester.pumpAndSettle();
      expect(find.text('本地文件删除后无法恢复。'), findsOneWidget);

      await tester.tap(find.widgetWithText(AppButton, '删除'));
      await tester.pumpAndSettle();

      expect(Get.find<TransfersController>().tasks, isEmpty);
      final remaining = (await memStore.listDownloads()).map((f) => f.name).toList();
      expect(remaining, ['keep_me.csv']);
      expect(Get.find<DownloadsController>().files.map((f) => f.name), ['keep_me.csv']);
    });

    testWidgets('TransfersPage 批量删除：全选跳过进行中任务，勾选后批量删除记录与本地文件（手机 390×844）', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final p1 = await memStore.downloadPath('oss-1', 'batch_a.csv');
      final p2 = await memStore.downloadPath('oss-1', 'batch_b.csv');
      await memStore.writeBytes(p1, List<int>.filled(1024, 1));
      await memStore.writeBytes(p2, List<int>.filled(2048, 2));
      await Get.find<DownloadsController>().load();

      final now = DateTime.now();
      fakeTransfers
        ..emit(
          TransferProgress(
            id: 't-active',
            direction: TransferDirection.down,
            protocol: TransferProtocol.s3,
            sessionId: 's3:oss-1',
            remotePath: '/b/running.bin',
            localPath: '/downloads/oss-1/running.bin',
            done: 100,
            total: 1000,
            bytesPerSec: 50,
            state: TransferState.running,
            hostLabel: 'OSS · b',
            createdAt: now,
          ),
        )
        ..emit(
          TransferProgress(
            id: 't-fail',
            direction: TransferDirection.down,
            protocol: TransferProtocol.s3,
            sessionId: 's3:oss-1',
            remotePath: '/b/failed.bin',
            localPath: '/downloads/oss-1/failed.bin',
            done: 0,
            total: 500,
            bytesPerSec: 0,
            state: TransferState.failed,
            error: 'timeout',
            hostLabel: 'OSS · b',
            createdAt: now,
          ),
        )
        ..emit(
          TransferProgress(
            id: 't-done-1',
            direction: TransferDirection.down,
            protocol: TransferProtocol.s3,
            sessionId: 's3:oss-1',
            remotePath: '/b/batch_a.csv',
            localPath: p1,
            done: 1024,
            total: 1024,
            bytesPerSec: 0,
            state: TransferState.done,
            hostLabel: 'OSS · b',
            createdAt: now,
          ),
        )
        ..emit(
          TransferProgress(
            id: 't-done-2',
            direction: TransferDirection.down,
            protocol: TransferProtocol.s3,
            sessionId: 's3:oss-1',
            remotePath: '/b/batch_b.csv',
            localPath: p2,
            done: 2048,
            total: 2048,
            bytesPerSec: 0,
            state: TransferState.done,
            hostLabel: 'OSS · b',
            createdAt: now,
          ),
        );

      await tester.pumpWidget(_wrapPage(const TransfersPage()));
      await tester.pumpAndSettle();

      // 进入多选模式并点击全选（仅勾选 3 条已结束记录，不勾选进行中任务）。
      await tester.tap(find.text('选择'));
      await tester.pumpAndSettle();
      expect(find.text('已选 0 项'), findsOneWidget);

      await tester.tap(find.text('全选'));
      await tester.pumpAndSettle();
      expect(find.text('已选 3 项'), findsOneWidget);
      expect(find.text('取消全选'), findsOneWidget);

      // 点击底部悬浮批量条的「删除」→ 弹出确认框，包含 2 个本地文件勾选项。
      await tester.tap(find.widgetWithText(AppButton, '删除'));
      await tester.pumpAndSettle();
      expect(find.text('批量删除传输记录'), findsOneWidget);
      expect(find.textContaining('同时删除 2 个已下载的本地文件'), findsOneWidget);

      await tester.tap(find.byType(AppCheckboxLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(AppButton, '删除').last);
      await tester.pumpAndSettle();

      // 仅保留进行中任务，2 个本地下载文件同步清空，自动退出多选模式。
      final tc = Get.find<TransfersController>();
      expect(tc.selecting.value, isFalse);
      expect(tc.tasks.map((t) => t.id).toList(), ['t-active']);
      expect(await memStore.listDownloads(), isEmpty);
      expect(Get.find<DownloadsController>().files, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('DownloadsPage 支持单删确认与批量删除（Glass 风格 390×844 无溢出）', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final p1 = await memStore.downloadPath('oss-1', 'file_1.bin');
      final p2 = await memStore.downloadPath('oss-1', 'file_2.bin');
      await memStore.writeBytes(p1, List<int>.filled(1024, 1));
      await memStore.writeBytes(p2, List<int>.filled(2048, 2));

      await tester.pumpWidget(
        _wrapPage(const DownloadsPage(), style: VisualStyle.glass),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('选择'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('全选'));
      await tester.pumpAndSettle();
      expect(find.text('已选 2 项'), findsOneWidget);

      await tester.tap(find.widgetWithText(AppButton, '删除'));
      await tester.pumpAndSettle();
      expect(find.text('批量删除已下载文件'), findsOneWidget);

      // GlassDialog.show 渲染的确认按钮文本为「删除」
      await tester.tap(find.text('删除').last);
      await tester.pumpAndSettle();

      expect(await memStore.listDownloads(), isEmpty);
      expect(Get.find<DownloadsController>().files, isEmpty);
      expect(tester.takeException(), isNull);
    });
  });
}
