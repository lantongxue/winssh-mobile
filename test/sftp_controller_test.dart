import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/features/sftp/sftp_controller.dart';
import 'package:winssh/db/database.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/dart_engine.dart';
import 'package:winssh/engine/ssh/dart_ssh_api.dart';
import 'package:winssh/engine/stub/stub_sftp.dart';
import 'package:winssh/engine/transfers/dart_transfers_api.dart';
import 'package:winssh/state/hosts_controller.dart';
import 'package:winssh/state/sessions_controller.dart';
import 'package:winssh/state/settings_controller.dart';

/// SFTP 视图选项（§5.5 P1）：隐藏文件显示 + 排序（目录恒在前，同键名称兜底）。
/// 纯逻辑测试：直接构造控制器并注入 entries，不触发 onInit/网络。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  RemoteEntry e(
    String name,
    RemoteEntryKind kind, {
    int size = 0,
    int mtime = 0,
  }) => RemoteEntry(
    name: name,
    kind: kind,
    size: size,
    mtimeMs: mtime,
    mode: 0x1A4,
    uid: 1000,
    gid: 1000,
  );

  test('hidden files are visible by default', () {
    final c = SftpController();
    c.entries.assignAll([
      e('.hidden', RemoteEntryKind.file),
      e('visible', RemoteEntryKind.file),
    ]);

    expect(c.showHidden.value, isTrue);
    expect(c.visible.map((x) => x.name), ['.hidden', 'visible']);
  });

  test(
    'visible filters hidden, sorts by key, dirs first with name tiebreak',
    () {
      final c = SftpController();
      c.entries.assignAll([
        e('b.txt', RemoteEntryKind.file, size: 100, mtime: 30),
        e('a.txt', RemoteEntryKind.file, size: 300, mtime: 10),
        e('.hidden', RemoteEntryKind.file, size: 50, mtime: 20),
        e('zdir', RemoteEntryKind.dir, mtime: 5),
        e('adir', RemoteEntryKind.dir, mtime: 40),
      ]);

      c.showHidden.value = false;
      // 名称升序、目录在前、隐藏文件过滤。
      expect(c.visible.map((x) => x.name), ['adir', 'zdir', 'a.txt', 'b.txt']);

      // 开启隐藏文件 → '.' 条目出现（排在字母前）。
      c.showHidden.value = true;
      expect(c.visible.map((x) => x.name), [
        'adir',
        'zdir',
        '.hidden',
        'a.txt',
        'b.txt',
      ]);

      // 按大小降序：目录仍在前（同 size 以名称兜底），文件大→小。
      c.sort.value = SftpSort.size;
      expect(c.visible.map((x) => x.name), [
        'adir',
        'zdir',
        'a.txt',
        'b.txt',
        '.hidden',
      ]);

      // 按修改时间降序：目录仍在前，文件新→旧。
      c.sort.value = SftpSort.time;
      expect(c.visible.map((x) => x.name), [
        'adir',
        'zdir',
        'b.txt',
        '.hidden',
        'a.txt',
      ]);

      // 关闭隐藏文件 → 过滤恢复，排序保持。
      c.showHidden.value = false;
      expect(c.visible.map((x) => x.name), ['adir', 'zdir', 'b.txt', 'a.txt']);
    },
  );

  test('selection: toggle, select-all, file count, exit clears', () {
    final c = SftpController();
    c.entries.assignAll([
      e('a.txt', RemoteEntryKind.file, size: 10),
      e('b.txt', RemoteEntryKind.file, size: 20),
      e('sub', RemoteEntryKind.dir),
      e('.hidden', RemoteEntryKind.file, size: 5),
    ]);
    c.enterSelect();
    expect(c.selecting.value, isTrue);
    expect(c.selected, isEmpty);

    c.toggleSelect('a.txt');
    c.toggleSelect('sub');
    expect(c.isSelected('a.txt'), isTrue);
    expect(c.selected.length, 2);
    // 目录不计入批量下载文件数。
    expect(c.selectedFileCount, 1);

    c.toggleSelect('a.txt');
    expect(c.isSelected('a.txt'), isFalse);
    expect(c.selectedFileCount, 0);

    // 全选 → 当前可见项（默认包含隐藏文件）。
    c.toggleSelectAll();
    expect(c.selected, unorderedEquals(['.hidden', 'a.txt', 'b.txt', 'sub']));
    expect(c.selectedFileCount, 3);

    // 已全选 → 再点清空。
    c.toggleSelectAll();
    expect(c.selected, isEmpty);

    // 退出选择 → 模式关闭 + 清空。
    c.toggleSelect('b.txt');
    c.exitSelect();
    expect(c.selecting.value, isFalse);
    expect(c.selected, isEmpty);
  });

  group('上传完成刷新当前目录（§5.5）', () {
    late Directory tempDir;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      tempDir = await Directory.systemTemp.createTemp('sftp_ctrl_test_');
      Engine.register(DartEngineApi.forTest(dbPath: '${tempDir.path}/test.db'));
      Get.testMode = true;
      Get.put(SettingsController());
      Get.put(HostsController());
      Get.put(SessionsController());
    });

    tearDown(() async {
      Get.reset();
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } on FileSystemException {
        // 句柄占用，best-effort 清理。
      }
    });

    Future<void> waitUntil(
      bool Function() cond, {
      Duration timeout = const Duration(seconds: 5),
    }) async {
      final end = DateTime.now().add(timeout);
      while (!cond()) {
        if (DateTime.now().isAfter(end)) {
          fail('condition not met within $timeout');
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    /// 占位引擎走 hostkey/auth 全流程连上，开 SFTP 页（首目录 = home）。
    Future<SftpController> opened() async {
      final sessions = Get.find<SessionsController>();
      final entry = await sessions.connect(
        const HostRow(
          id: 'h1',
          name: 'Prod',
          user: 'deploy',
          hostname: 'prod.example.com',
          password: 'secret',
        ),
      );
      await waitUntil(() => entry.state.value == SessionState.hostkey);
      await sessions.respondHostKey(entry, true);
      await waitUntil(() => entry.state.value == SessionState.auth);
      await sessions.submitPassword(entry, 'secret');
      await waitUntil(() => entry.state.value == SessionState.ready);
      Get.routing.args = {'sessionId': entry.id};
      final c = Get.put(SftpController());
      await waitUntil(() => c.entries.isNotEmpty);
      return c;
    }

    /// 与 upload() 同口径：分块暂存 → commit，返回任务 id。
    Future<String> upload(String remotePath) async {
      final sessionId = Get.arguments['sessionId'] as String;
      final id = await Engine.instance.transfers.uploadStage(
        sessionId,
        remotePath,
        3,
      );
      await Engine.instance.transfers.uploadChunk(
        id,
        base64Encode(utf8.encode('abc')),
      );
      return Engine.instance.transfers.uploadCommit(id);
    }

    test('当前目录上传完成 → 列表出现新文件', () async {
      final c = await opened();
      expect(c.path.value, StubFs.home);
      await upload(c.join('uploaded.txt'));
      await waitUntil(() => c.entries.any((e) => e.name == 'uploaded.txt'));
    });

    test('非当前目录上传完成 → 不刷新当前列表', () async {
      final c = await opened();
      String? doneId;
      final sub = Engine.instance.transfers.onProgress.listen((p) {
        if (p.state == TransferState.done) doneId = p.id;
      });
      final id = await upload('${StubFs.home}/shared/elsewhere.txt');
      await waitUntil(() => doneId == id);
      expect(c.entries.any((e) => e.name == 'elsewhere.txt'), isFalse);
      await sub.cancel();
    });

    test('不限单文件：>256MB 流式分块落暂存', () async {
      // 磁盘暂存引擎：占位引擎会把整文件缓冲进内存，换真实暂存实现。
      final staging = await Directory('${tempDir.path}/staging').create();
      final native = DartEngineApi.forTest(dbPath: '${tempDir.path}/wrap.db');
      Engine.register(_DiskStagingEngine(
        native,
        DartTransfersApi(
          DartSshApi(DatabaseService.openInMemory()),
          stagingDir: () async => staging,
        ),
      ));
      // 稀疏文件 257MB：旧上限 256MB 之上，盘上只占一个块。
      const size = 257 * 1024 * 1024;
      final big = File('${tempDir.path}/big.bin');
      final raf = await big.open(mode: FileMode.write);
      await raf.setPosition(size - 1);
      await raf.writeByte(0);
      await raf.close();

      final c = await opened();
      await c.uploadFile(
        'big.bin',
        size,
        big.openRead().map(Uint8List.fromList),
      );

      final parts = staging.listSync().whereType<File>().toList();
      expect(parts, hasLength(1));
      expect(parts.single.lengthSync(), size);
    });
  });
}

/// 只换 transfers 面为磁盘暂存，其余委托占位引擎。
class _DiskStagingEngine implements EngineApi {
  _DiskStagingEngine(this._inner, this.transfers);

  final DartEngineApi _inner;

  @override
  final TransfersApi transfers;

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
  BackupApi get backup => _inner.backup;
  @override
  BackupSyncApi get backupSync => _inner.backupSync;
  @override
  EasyTierApi get easytier => _inner.easytier;
}
