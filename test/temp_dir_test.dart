/// 临时目录解析的回归测试。
///
/// 背景（macOS 实测踩坑）：`path_provider` 在 macOS 上把
/// `getTemporaryDirectory()` 实现为
/// `~/Library/Containers/<bundle>/Data/Library/Caches/<bundle>`，
/// 该子目录**首次运行并不存在**，且插件不负责创建。直接在里面写文件会得到
/// `FileSystemException: Cannot open file`（Dart IO 的固定文案），
/// 远端备份恢复因此失败。`appTempDir` 必须先确保目录存在。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:winssh/utils/temp_dir.dart';

void main() {
  late Directory sandbox;
  late Directory base;

  setUp(() {
    base = Directory.systemTemp.createTempSync('temp_dir_test_');
    sandbox = Directory(base.path);
  });

  tearDown(() {
    try {
      if (base.existsSync()) base.deleteSync(recursive: true);
    } on FileSystemException {
      // best-effort
    }
  });

  test('override 目录不存在时被创建（macOS Caches/<bundle> 场景）', () async {
    final missing = '${sandbox.path}/Caches/net.winssh.winssh';
    expect(Directory(missing).existsSync(), isFalse);

    final dir = await appTempDir(override: missing);

    expect(dir.path, missing);
    expect(Directory(missing).existsSync(), isTrue);
  });

  test('override 目录已存在时原样返回（幂等）', () async {
    final existing = Directory('${sandbox.path}/already')..createSync();
    final dir = await appTempDir(override: existing.path);
    expect(dir.path, existing.path);
    expect(existing.existsSync(), isTrue);
  });

  test('创建出的目录可写入——这正是恢复流程需要的能力', () async {
    final missing = '${sandbox.path}/Caches/net.winssh.winssh';
    final dir = await appTempDir(override: missing);

    final file = File('${dir.path}/winssh_restore_0.wspbak');
    await file.writeAsBytes([1, 2, 3], flush: true);

    expect(file.readAsBytesSync(), [1, 2, 3]);
  });

  test('override 建不出来时退回 systemTemp（不直接失败）', () async {
    // 用一个「父路径是文件」的非法目录，create 必然失败。
    final blocker = File('${sandbox.path}/blocker')..writeAsStringSync('x');
    final impossible = '${blocker.path}/sub';

    final dir = await appTempDir(override: impossible);

    expect(dir.path, Directory.systemTemp.path);
    expect(dir.existsSync(), isTrue);
  });
}
