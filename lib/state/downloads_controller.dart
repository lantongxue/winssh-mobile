import 'dart:async';

import 'package:get/get.dart';

import '../engine/api.dart';
import '../engine/file_store_base.dart';
import '../utils/share.dart';

/// 已下载文件管理（§5.8 存储组）：
/// - 实时监听下载完成事件自动刷新列表与占用体积；
/// - 暴露实际下载目录路径 [downloadsDir]，支持桌面端直开系统目录与移动端零拷贝分享/保存。
class DownloadsController extends GetxController {
  DownloadsController({FileStore? store}) : _store = store ?? createFileStore();

  final files = <StoredFile>[].obs;
  final totalSize = 0.obs;
  final downloadsDir = ''.obs;
  final loading = false.obs;
  final selecting = false.obs;
  final selected = <String>{}.obs;

  final FileStore _store;
  StreamSubscription<TransferProgress>? _transferSub;

  /// 下载落盘共用同一存储实例（SFTP / S3 下载目标路径计算）。
  FileStore get store => _store;

  List<StoredFile> get selectedFiles =>
      files.where((f) => selected.contains(f.path)).toList();

  int get selectedTotalSize =>
      selectedFiles.fold<int>(0, (sum, f) => sum + f.size);

  bool get allSelected =>
      files.isNotEmpty && files.every((f) => selected.contains(f.path));

  void enterSelect([String? initialPath]) {
    selecting.value = true;
    selected.clear();
    if (initialPath != null && files.any((f) => f.path == initialPath)) {
      selected.add(initialPath);
    }
  }

  void exitSelect() {
    selecting.value = false;
    selected.clear();
  }

  void toggleSelect(String path) {
    if (selected.contains(path)) {
      selected.remove(path);
    } else {
      selected.add(path);
    }
  }

  void toggleSelectAll() {
    if (files.isEmpty) return;
    if (allSelected) {
      selected.clear();
    } else {
      selected.assignAll(files.map((f) => f.path));
    }
  }

  @override
  void onInit() {
    super.onInit();
    load();
    try {
      _transferSub = Engine.instance.transfers.onProgress.listen((p) {
        if (p.direction == TransferDirection.down &&
            p.state == TransferState.done) {
          load();
        }
      });
    } catch (_) {
      // 单元测试独立实例化 DownloadsController 且未注册 Engine 时跳过订阅。
    }
  }

  @override
  void onClose() {
    _transferSub?.cancel();
    super.onClose();
  }

  Future<void> load() async {
    loading.value = true;
    try {
      downloadsDir.value = await _store.downloadsRootPath();
      final list = await _store.listDownloads();
      files.assignAll(list);
      totalSize.value = list.fold<int>(0, (sum, f) => sum + f.size);
      final validPaths = list.map((f) => f.path).toSet();
      selected.removeWhere((p) => !validPaths.contains(p));
      if (selecting.value && list.isEmpty) {
        selecting.value = false;
      }
    } finally {
      loading.value = false;
    }
  }

  Future<void> delete(String path) async {
    await _store.delete(path);
    selected.remove(path);
    await load();
  }

  Future<int> deleteMany(Iterable<String> paths) async {
    final targets = paths.toSet();
    if (targets.isEmpty) return 0;
    for (final p in targets) {
      await _store.delete(p);
    }
    selected.removeAll(targets);
    await load();
    return targets.length;
  }

  Future<void> share(String path) => shareFile(path);

  Future<void> reveal(String path) => revealInFolder(path);

  Future<void> copyPath(String path) => copyFilePath(path);

  Future<void> openDownloadsFolder() async {
    final dir = downloadsDir.value.isNotEmpty
        ? downloadsDir.value
        : await _store.downloadsRootPath();
    await revealInFolder(dir);
  }
}
