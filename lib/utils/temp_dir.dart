/// 临时目录解析：保证返回的目录**确实存在**。
///
/// `getTemporaryDirectory()` 只给路径、不保证目录已建。macOS 沙盒下
/// path_provider 返回的是 `~/Library/Containers/<bundle>/Data/Library/Caches/<bundle>`
/// （NSCachesDirectory + bundle id），该子目录首次运行时并不存在，
/// 直接往里写文件会得到 `FileSystemException: Cannot open file`。
/// 备份导出 / 远端恢复 / 导入预览都写临时包，统一从这里取目录。
library;

import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 取一个已存在的临时目录；缺失时按需创建。
///
/// - [override] 为测试注入的目录（原样使用，不做路径猜测）；
/// - 未注入时优先 `getTemporaryDirectory()`，失败则退回 [Directory.systemTemp]
///   （沙盒内 = `Data/tmp`，由系统创建，始终可写）。
///
/// 两种候选都建不出来时抛 [FileSystemException]，由调用方翻成引擎文案。
Future<Directory> appTempDir({String? override}) async {
  final candidates = <Directory>[];
  if (override != null) {
    candidates.add(Directory(override));
  } else {
    try {
      candidates.add(Directory((await getTemporaryDirectory()).path));
    } catch (_) {
      // 插件不可用（后台 isolate / 单测）时不阻断，退回 systemTemp。
    }
  }
  candidates.add(Directory.systemTemp);

  Object? lastError;
  for (final dir in candidates) {
    try {
      // create 幂等：已存在不会报错，父级缺失一并建出来。
      await dir.create(recursive: true);
      return dir;
    } on FileSystemException catch (e) {
      lastError = e;
    }
  }
  throw lastError as FileSystemException;
}
