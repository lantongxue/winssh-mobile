import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/features/settings/backup_sync_page.dart';
import 'package:winssh/l10n/translations.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/dart_engine.dart';
import 'package:winssh/ui/theme.dart';
import 'package:winssh/ui/toggle.dart';

/// 备份同步页流程（§6.5 P1）：配置读写、明文上传引导、云端清单、
/// 错口令内联重试恢复、删除副本、S3 预设预填。远端 wire 语义在 Dart 引擎侧
/// （M1/P1 落地，对回环假 WebDAV），这里用假 BackupSyncApi 走 UI 契约。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const fileName = 'winssh_backup_20261127_120000.wspbak';

  late DartEngineApi native;
  late _FakeBackupSyncApi sync;
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('backup_sync_page_test_');
    native = DartEngineApi.forTest(dbPath: '${tempDir.path}/test.db');
    sync = _FakeBackupSyncApi();
    Engine.register(_FakeNative(native, sync));
    Get.testMode = true;
  });

  tearDown(() async {
    Get.reset();
    try {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows 句柄占用，best-effort 清理。
    }
  });

  // 与 widget_test 同口径：固定 pump 序列（busy 态 AppSpinner 无限动画，
  // pumpAndSettle 不会收敛）。
  Future<void> pumpPage(WidgetTester tester) async {
    await tester.pumpWidget(
      LiquidGlassWidgets.wrap(
        theme: buildGlassTheme(),
        brightnessResolver: Theme.maybeBrightnessOf,
        child: GetMaterialApp(
          translations: AppTranslations(),
          locale: const Locale('zh'),
          fallbackLocale: const Locale('en'),
          theme: buildAppTheme(Brightness.light),
          home: const BackupSyncPage(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> tapFinder(WidgetTester tester, Finder finder) async {
    // 表单页较长：目标未构建时先滚动到可见。
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        finder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> tapAndSettle(WidgetTester tester, String label) =>
      tapFinder(tester, find.text(label));

  /// 送走 toast 的 2200ms 自动关闭定时器，避免测试结束时 Timer 仍挂起。
  Future<void> flushToast(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 2400));
    await tester.pump(const Duration(milliseconds: 300));
  }

  // 页面表单有多个输入框：只取对话框里的那个。
  final dialogField = find.descendant(
    of: find.byType(Dialog),
    matching: find.byType(EditableText),
  );

  testWidgets('载入配置：WebDAV 字段与上次备份状态展示', (tester) async {
    sync.config = const BackupConfig(
      enabled: true,
      webdav: WebdavConfig(
        endpoint: 'https://dav.test.example/dav/',
        username: 'alice',
      ),
      lastBackupAt: '2026-11-27 10:00:00',
      lastBackupStatus: '备份成功',
    );
    await pumpPage(tester);

    expect(find.text('https://dav.test.example/dav/'), findsOneWidget);
    expect(find.text('alice'), findsOneWidget);
    expect(find.text('上次备份 2026-11-27 10:00:00'), findsOneWidget);
    expect(find.text('备份成功'), findsOneWidget);
    final sw = tester.widget<AppSwitch>(find.byType(AppSwitch).first);
    expect(sw.value, isTrue);
  });

  testWidgets('自动备份开关：切换即落库', (tester) async {
    await pumpPage(tester);
    expect(sync.saved, isEmpty);

    await tapFinder(tester, find.byType(AppSwitch).first);
    expect(sync.saved, isNotEmpty);
    expect(sync.saved.last.enabled, isTrue);
  });

  testWidgets('明文备份：先引导加密，取消不上传；确认后上传并读回状态', (tester) async {
    await pumpPage(tester);

    await tapAndSettle(tester, '立即备份');
    expect(find.text('明文上传？'), findsOneWidget);
    await tapAndSettle(tester, '取消');
    expect(sync.backedUp, isEmpty);

    await tapAndSettle(tester, '立即备份');
    await tapAndSettle(tester, '仍要明文上传');
    expect(sync.backedUp, hasLength(1));
    expect(find.text('已上传 $fileName'), findsOneWidget);
    // 引擎写回的上次备份状态读回展示（状态行在页首，滚回去看）。
    await tester.scrollUntilVisible(
      find.text('备份成功'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('备份成功'), findsOneWidget);
    await flushToast(tester);
  });

  testWidgets('加密备份：跳过明文引导', (tester) async {
    sync.config = const BackupConfig(encrypt: true, password: 'pw');
    await pumpPage(tester);

    await tapAndSettle(tester, '立即备份');
    expect(find.text('明文上传？'), findsNothing);
    expect(sync.backedUp, hasLength(1));
    expect(sync.backedUp.single.password, 'pw');
    await flushToast(tester);
  });

  testWidgets('云端恢复：连接成功后列清单，错口令内联重试', (tester) async {
    sync.files = [
      const BackupRemoteFile(
        name: fileName,
        size: 2048,
        updatedAt: '2026-11-27 12:00:00',
      ),
    ];
    sync.correctPassword = 'pw';
    await pumpPage(tester);

    await tapAndSettle(tester, '测试连接');
    expect(find.text('连接成功'), findsOneWidget);
    expect(find.text('2026-11-27 12:00:00'), findsOneWidget);
    await flushToast(tester);

    // 点副本行 → 恢复对话框（整库覆盖警示 + 可选密码）。
    await tapAndSettle(tester, '2026-11-27 12:00:00');
    expect(find.text('从云端恢复'), findsOneWidget);

    await tester.enterText(dialogField, 'wrong');
    await tapAndSettle(tester, '恢复');
    expect(find.text('解密失败：密码错误或备份文件已损坏'), findsOneWidget);
    expect(find.text('从云端恢复'), findsOneWidget);

    await tester.enterText(dialogField, 'pw');
    await tapAndSettle(tester, '恢复');
    expect(sync.restored, [(fileName, 'wrong'), (fileName, 'pw')]);
    expect(find.text('已从云端恢复'), findsOneWidget);
    await flushToast(tester);
  });

  testWidgets('云端恢复：取消对话框即中止', (tester) async {
    sync.files = [
      const BackupRemoteFile(
        name: fileName,
        size: 2048,
        updatedAt: '2026-11-27 12:00:00',
      ),
    ];
    await pumpPage(tester);
    await tapAndSettle(tester, '测试连接');
    await flushToast(tester);

    await tapAndSettle(tester, '2026-11-27 12:00:00');
    expect(find.text('从云端恢复'), findsOneWidget);
    await tapAndSettle(tester, '取消');
    expect(sync.restored, isEmpty);
  });

  testWidgets('删除副本：菜单进入，确认后删除并刷新清单', (tester) async {
    sync.files = [
      const BackupRemoteFile(
        name: fileName,
        size: 2048,
        updatedAt: '2026-11-27 12:00:00',
      ),
    ];
    await pumpPage(tester);
    await tapAndSettle(tester, '测试连接');
    await flushToast(tester);

    await tapFinder(tester, find.byTooltip(fileName));
    await tapAndSettle(tester, '删除副本');
    expect(find.text('删除云端副本？'), findsOneWidget);
    await tapAndSettle(tester, '删除副本');

    expect(sync.deleted, [fileName]);
    expect(find.text('已删除副本'), findsOneWidget);
    expect(find.text('云端暂无备份副本'), findsOneWidget);
    await flushToast(tester);
  });

  testWidgets('S3：切换协议，选服务商预填端点与寻址风格', (tester) async {
    await pumpPage(tester);

    await tapAndSettle(tester, 'S3');
    expect(find.text('服务商'), findsOneWidget);
    expect(find.text('Amazon S3'), findsOneWidget);

    await tapAndSettle(tester, 'Amazon S3');
    await tapAndSettle(tester, '阿里云 OSS');

    expect(sync.saved.last.s3.preset, 'aliyun');
    expect(sync.saved.last.s3.endpoint, 'https://oss-cn-hangzhou.aliyuncs.com');
    expect(sync.saved.last.s3.pathStyle, isFalse);
    expect(find.text('https://oss-cn-hangzhou.aliyuncs.com'), findsOneWidget);
  });
}

/// 只替换 backupSync 面，其余委托 DartEngineApi。
class _FakeNative implements EngineApi {
  _FakeNative(this._inner, this.backupSync);

  final DartEngineApi _inner;

  @override
  final BackupSyncApi backupSync;

  @override
  HostsApi get hosts => _inner.hosts;

  @override
  CredentialsApi get credentials => _inner.credentials;

  @override
  TrustedHostsApi get trustedHosts => _inner.trustedHosts;

  @override
  SettingsApi get settings => _inner.settings;

  @override
  SshApi get ssh => _inner.ssh;

  @override
  SftpApi get sftp => _inner.sftp;

  @override
  S3Api get s3 => _inner.s3;

  @override
  WebdavApi get webdav => _inner.webdav;

  @override
  TransfersApi get transfers => _inner.transfers;

  @override
  BackupApi get backup => _inner.backup;

  @override
  EasyTierApi get easytier => _inner.easytier;
}

class _FakeBackupSyncApi implements BackupSyncApi {
  BackupConfig config = const BackupConfig();
  List<BackupRemoteFile> files = [];
  String? correctPassword;

  final saved = <BackupConfig>[];
  final tested = <BackupConfig>[];
  final backedUp = <BackupConfig>[];
  final restored = <(String, String?)>[];
  final deleted = <String>[];

  static const _presets = [
    S3PresetInfo(
      id: 'aws',
      name: 'Amazon S3',
      defaultEndpoint: 'https://s3.amazonaws.com',
      defaultRegion: 'us-east-1',
      pathStyle: true,
    ),
    S3PresetInfo(
      id: 'aliyun',
      name: '阿里云 OSS',
      defaultEndpoint: 'https://oss-cn-hangzhou.aliyuncs.com',
      defaultRegion: '',
      pathStyle: false,
    ),
    S3PresetInfo(
      id: 'tencent',
      name: '腾讯云 COS',
      defaultEndpoint: 'https://cos.ap-guangzhou.myqcloud.com',
      defaultRegion: '',
      pathStyle: false,
    ),
    S3PresetInfo(
      id: 'qiniu',
      name: '七牛云 Kodo',
      defaultEndpoint: 'https://s3.cn-east-1.qiniucs.com',
      defaultRegion: 'cn-east-1',
      pathStyle: false,
    ),
    S3PresetInfo(
      id: 'minio',
      name: '自定义 / MinIO',
      defaultEndpoint: 'http://127.0.0.1:9000',
      defaultRegion: '',
      pathStyle: true,
    ),
  ];

  @override
  Future<BackupConfig> configGet() async => config;

  @override
  Future<void> configSet(BackupConfig c) async {
    saved.add(c);
    config = c;
  }

  @override
  Future<List<S3PresetInfo>> s3Presets() async => _presets;

  @override
  Future<void> test(BackupConfig c) async {
    tested.add(c);
  }

  @override
  Future<String> backupNow(BackupConfig c) async {
    backedUp.add(c);
    config = c.copyWith(
      lastBackupAt: '2026-11-27 12:00:00',
      lastBackupStatus: '备份成功',
    );
    return 'winssh_backup_20261127_120000.wspbak';
  }

  @override
  Future<List<BackupRemoteFile>> list(BackupConfig c) async => files;

  @override
  Future<void> restore(BackupConfig c, String name, {String? password}) async {
    restored.add((name, password));
    if (correctPassword != null && password != correctPassword) {
      throw const EngineException('解密失败：密码错误或备份文件已损坏');
    }
  }

  @override
  Future<void> delete(BackupConfig c, String name) async {
    deleted.add(name);
    files = files.where((f) => f.name != name).toList();
  }

  @override
  Future<bool> autoCheck() async => false;
}
