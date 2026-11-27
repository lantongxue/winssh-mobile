import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:winssh/features/sftp/sftp_controller.dart';
import 'package:winssh/native/api.dart';

/// SFTP 视图选项（§5.5 P1）：隐藏文件过滤 + 排序（目录恒在前，同键名称兜底）。
/// 纯逻辑测试：直接构造控制器并注入 entries，不触发 onInit/网络。
void main() {
  RemoteEntry e(
    String name,
    RemoteEntryKind kind, {
    int size = 0,
    int mtime = 0,
  }) =>
      RemoteEntry(
        name: name,
        kind: kind,
        size: size,
        mtimeMs: mtime,
        mode: 0x1A4,
        uid: 1000,
        gid: 1000,
      );

  test('visible filters hidden, sorts by key, dirs first with name tiebreak',
      () {
    final c = SftpController();
    c.entries.assignAll([
      e('b.txt', RemoteEntryKind.file, size: 100, mtime: 30),
      e('a.txt', RemoteEntryKind.file, size: 300, mtime: 10),
      e('.hidden', RemoteEntryKind.file, size: 50, mtime: 20),
      e('zdir', RemoteEntryKind.dir, mtime: 5),
      e('adir', RemoteEntryKind.dir, mtime: 40),
    ]);

    // 默认：名称升序、目录在前、隐藏文件过滤。
    expect(c.visible.map((x) => x.name), ['adir', 'zdir', 'a.txt', 'b.txt']);

    // 开启隐藏文件 → '.' 条目出现（排在字母前）。
    c.showHidden.value = true;
    expect(
      c.visible.map((x) => x.name),
      ['adir', 'zdir', '.hidden', 'a.txt', 'b.txt'],
    );

    // 按大小降序：目录仍在前（同 size 以名称兜底），文件大→小。
    c.sort.value = SftpSort.size;
    expect(
      c.visible.map((x) => x.name),
      ['adir', 'zdir', 'a.txt', 'b.txt', '.hidden'],
    );

    // 按修改时间降序：目录仍在前，文件新→旧。
    c.sort.value = SftpSort.time;
    expect(
      c.visible.map((x) => x.name),
      ['adir', 'zdir', 'b.txt', '.hidden', 'a.txt'],
    );

    // 关闭隐藏文件 → 过滤恢复，排序保持。
    c.showHidden.value = false;
    expect(c.visible.map((x) => x.name), ['adir', 'zdir', 'b.txt', 'a.txt']);
  });
}
