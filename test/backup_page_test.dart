import 'dart:typed_data';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart' show XFile;
import 'package:winssh/features/settings/backup_page.dart';
import 'package:winssh/l10n/translations.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/dart_engine.dart';
import 'package:winssh/state/hosts_controller.dart';
import 'package:winssh/state/settings_controller.dart';
import 'package:winssh/ui/theme.dart';

/// 备份页流程（§6.5）：加密导入取密码 → 错口令内联重试 → 预览确认 → 整库恢复
/// 后刷新内存态；明文导出引导。容器字节互证在 Dart 引擎侧（M1 落地），
/// 这里用假 BackupApi 走 UI 契约；Picker 经 seam 注入。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DartEngineApi native;
  late _FakeBackupApi backup;
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('backup_page_test_');
    native = DartEngineApi.forTest(dbPath: '${tempDir.path}/test.db');
    backup = _FakeBackupApi();
    Engine.register(_FakeNative(native, backup));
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
          home: BackupPage(
            pickFile: () async => _TestFile('/tmp/backup.wspbak'),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> tapAndSettle(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  /// 送走 toast 的 2200ms 自动关闭定时器，避免测试结束时 Timer 仍挂起。
  Future<void> flushToast(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 2400));
    await tester.pump(const Duration(milliseconds: 300));
  }

  // 页面导出区还有一个密码框：只取对话框里的那个。
  final dialogField = find.descendant(
    of: find.byType(Dialog),
    matching: find.byType(EditableText),
  );

  testWidgets('加密导入：错口令内联重试，确认后带密码恢复并刷新主机列表', (tester) async {
    backup
      ..encrypted = true
      ..correctPassword = 'pw'
      ..onRestore = () => native.hosts.create(
        const HostRow(id: '', name: 'Restored', user: 'u', hostname: 'h'),
      );
    await native.hosts.create(
      const HostRow(id: '', name: 'Before', user: 'u', hostname: 'h'),
    );
    final hosts = Get.put(HostsController());
    Get.put(SettingsController());
    await pumpPage(tester);
    expect(hosts.hosts.length, 1);

    await tapAndSettle(tester, '选择备份文件…');
    // 加密备份 → 先弹解密密码框。
    expect(find.text('输入解密密码'), findsOneWidget);

    // 错口令：引擎错误内联展示，停留在密码框重试。
    await tester.enterText(dialogField, 'wrong');
    await tapAndSettle(tester, '解密并预览');
    expect(find.text('解密失败：密码错误或备份文件已损坏'), findsOneWidget);
    expect(find.text('输入解密密码'), findsOneWidget);
    expect(backup.restored, isEmpty);

    // 正确口令 → 预览确认 → 恢复。
    await tester.enterText(dialogField, 'pw');
    await tapAndSettle(tester, '解密并预览');
    expect(find.text('整库恢复'), findsOneWidget);
    expect(find.textContaining('2 台主机'), findsOneWidget);
    await tapAndSettle(tester, '恢复');

    expect(backup.inspected, ['wrong', 'pw']);
    expect(backup.restored, ['pw']);
    expect(find.text('已恢复备份'), findsOneWidget);
    // 恢复后内存态刷新：假恢复写入的新主机出现在列表。
    expect(hosts.hosts.length, 2);
    await flushToast(tester);
  });

  testWidgets('加密导入：取消密码框即中止，不落库', (tester) async {
    backup.encrypted = true;
    await pumpPage(tester);

    await tapAndSettle(tester, '选择备份文件…');
    expect(find.text('输入解密密码'), findsOneWidget);
    await tapAndSettle(tester, '取消');

    expect(backup.inspected, isEmpty);
    expect(backup.restored, isEmpty);
  });

  testWidgets('明文导入：不弹密码框，预览确认后无密码恢复', (tester) async {
    await pumpPage(tester);

    await tapAndSettle(tester, '选择备份文件…');
    expect(find.text('输入解密密码'), findsNothing);
    expect(find.text('整库恢复'), findsOneWidget);
    await tapAndSettle(tester, '恢复');

    expect(backup.inspected, [null]);
    expect(backup.restored, [null]);
    await flushToast(tester);
  });

  testWidgets('明文导出：先引导加密，取消则不导出', (tester) async {
    await pumpPage(tester);

    await tapAndSettle(tester, '导出并分享');
    expect(find.text('明文导出？'), findsOneWidget);
    await tapAndSettle(tester, '取消');
    expect(backup.exported, isEmpty);

    // 确认后仍要明文导出 → 以无密码导出。
    await tapAndSettle(tester, '导出并分享');
    await tapAndSettle(tester, '仍要明文导出');
    expect(backup.exported, [null]);
  });

  testWidgets('带密码导出：跳过明文引导', (tester) async {
    await pumpPage(tester);

    await tester.enterText(find.byType(EditableText), 'pw');
    await tapAndSettle(tester, '导出并分享');

    expect(find.text('明文导出？'), findsNothing);
    expect(backup.exported, ['pw']);
  });
}

/// 只替换 backup 面，其余委托 DartEngineApi（hosts/settings 供恢复后刷新走真契约）。
class _FakeNative implements EngineApi {
  _FakeNative(this._inner, this.backup);

  final DartEngineApi _inner;

  @override
  final BackupApi backup;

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
  BackupSyncApi get backupSync => _inner.backupSync;

  @override
  EasyTierApi get easytier => _inner.easytier;
}

class _FakeBackupApi implements BackupApi {
  bool encrypted = false;
  String? correctPassword;
  int hosts = 2;
  Future<void> Function()? onRestore;

  final inspected = <String?>[];
  final restored = <String?>[];
  final exported = <String?>[];

  @override
  Future<bool> isEncrypted(String path) async => encrypted;

  @override
  Future<BackupSummary> inspect(String path, {String? password}) async {
    inspected.add(password);
    if (encrypted && password != correctPassword) {
      throw const EngineException('解密失败：密码错误或备份文件已损坏');
    }
    return BackupSummary(
      hosts: hosts,
      credentials: 1,
      trustedHosts: 0,
      encrypted: encrypted,
    );
  }

  @override
  Future<void> restore(String path, {String? password}) async {
    restored.add(password);
    await onRestore?.call();
  }

  @override
  Future<BackupExport> export({String? password}) async {
    exported.add(password);
    return const BackupExport(path: '/tmp/backup.wspbak', size: 10);
  }
}

/// 测试用最小 PlatformFile（页面只消费 path）。
final class _TestFile extends PlatformFile {
  _TestFile(String path) : uri = Uri.file(path), xFile = XFile(path);

  @override
  final Uri uri;

  @override
  final XFile xFile;

  @override
  String get name => 'backup.wspbak';

  @override
  int? lengthSync() => 10;

  @override
  Future<int?> length() async => 10;

  @override
  Future<Uint8List> readAsBytes() async => Uint8List(0);

  @override
  Stream<Uint8List> readAsByteStream() => const Stream.empty();
}
