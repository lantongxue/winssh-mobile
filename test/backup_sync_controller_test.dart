import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/dart_engine.dart';
import 'package:winssh/state/backup_sync_controller.dart';

/// 自动备份触发（§6.5 P1）：启动/回前台检查到期，重叠触发跳过，
/// 占位阶段静默不可用。到期判定本身在引擎侧。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeSyncApi sync;
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('backup_sync_ctrl_test_');
    sync = _FakeSyncApi();
    final native = DartEngineApi.forTest(dbPath: '${tempDir.path}/test.db');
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

  /// 放行 check() 里的异步链。
  Future<void> flush() async {
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
  }

  test('启动检查一次，回前台再检查，其他生命周期不触发', () async {
    final c = Get.put(BackupSyncController());
    await flush();
    expect(sync.calls, 1);

    c.didChangeAppLifecycleState(AppLifecycleState.paused);
    c.didChangeAppLifecycleState(AppLifecycleState.inactive);
    await flush();
    expect(sync.calls, 1);

    c.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await flush();
    expect(sync.calls, 2);
  });

  test('上一次检查未结束时重叠触发跳过', () async {
    sync.gate = Completer<void>();
    final c = Get.put(BackupSyncController());
    await flush();
    expect(sync.calls, 1);

    // 第一次还挂在 gate 上：回前台不再叠一次。
    c.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await flush();
    expect(sync.calls, 1);

    sync.gate!.complete();
    await flush();
    c.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await flush();
    expect(sync.calls, 2);
  });

  test('引擎错误不打断 UI（失败状态由引擎落库）', () async {
    sync.error = const EngineException('解析备份配置失败');
    final c = Get.put(BackupSyncController());
    await flush();
    expect(sync.calls, 1);
    c.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await flush();
    expect(sync.calls, 2);
  });

  test('占位阶段静默不可用', () async {
    final dir = await Directory.systemTemp.createTemp('backup_sync_ctrl_test2_');
    Engine.register(DartEngineApi.forTest(dbPath: '${dir.path}/test.db'));
    Get.put(BackupSyncController());
    await flush();
    // 不抛异常即通过。
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows 句柄占用，best-effort 清理。
    }
  });
}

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

/// 只实现 autoCheck，其余面本测试不碰。
class _FakeSyncApi implements BackupSyncApi {
  int calls = 0;
  Completer<void>? gate;
  EngineException? error;

  @override
  Future<bool> autoCheck() async {
    calls++;
    if (gate != null) await gate!.future;
    if (error != null) throw error!;
    return false;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('unused in this test');
}
