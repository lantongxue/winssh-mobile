import 'package:get/get.dart';

import '../engine/mock/mock_files.dart';
import '../engine/mock/mock_files_base.dart';
import '../utils/share.dart';

/// 已下载文件管理（§5.8 存储组）：文件本体在 dataDir/downloads/，
/// 分享走系统面板（OS 层），删除只删文件。
class DownloadsController extends GetxController {
  final files = <StoredFile>[].obs;
  final totalSize = 0.obs;
  final loading = false.obs;

  final MockFileStore _store = createFileStore();

  /// 下载落盘共用同一存储实例（SFTP 下载目标路径计算）。
  MockFileStore get store => _store;

  @override
  void onInit() {
    super.onInit();
    load();
  }

  Future<void> load() async {
    loading.value = true;
    files.assignAll(await _store.listDownloads());
    totalSize.value = await _store.totalDownloadSize();
    loading.value = false;
  }

  Future<void> delete(String path) async {
    await _store.delete(path);
    await load();
  }

  Future<void> share(String path) => shareFile(path);
}