/// mock 下载/暂存文件存储接口（引擎接入后由 Dart 引擎直写真实 dataDir）。
abstract interface class MockFileStore {
  /// 下载目标路径；同名冲突自动追加 ` (1)` 序号（§10）。
  Future<String> downloadPath(String hostId, String fileName);
  Future<void> writeBytes(String path, List<int> bytes);
  Future<List<StoredFile>> listDownloads();
  Future<void> delete(String path);
  Future<int> totalDownloadSize();
}

class StoredFile {
  const StoredFile({
    required this.path,
    required this.name,
    required this.size,
    required this.modified,
    required this.hostId,
  });

  final String path;
  final String name;
  final int size;
  final DateTime modified;
  final String hostId;
}