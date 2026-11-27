import 'mock_files_base.dart';

/// 内存文件存储（web 预览 / widget 测试）。
class MemoryFileStore implements MockFileStore {
  final Map<String, List<int>> _files = {};
  final Map<String, DateTime> _modified = {};

  @override
  Future<String> downloadPath(String hostId, String fileName) async {
    final base = '/downloads/$hostId/$fileName';
    if (!_files.containsKey(base)) return base;
    final dot = fileName.lastIndexOf('.');
    final stem = dot > 0 ? fileName.substring(0, dot) : fileName;
    final ext = dot > 0 ? fileName.substring(dot) : '';
    for (var i = 1;; i++) {
      final candidate = '/downloads/$hostId/$stem ($i)$ext';
      if (!_files.containsKey(candidate)) return candidate;
    }
  }

  @override
  Future<void> writeBytes(String path, List<int> bytes) async {
    _files[path] = bytes;
    _modified[path] = DateTime.now();
  }

  @override
  Future<List<StoredFile>> listDownloads() async {
    final result = <StoredFile>[];
    for (final entry in _files.entries) {
      if (!entry.key.startsWith('/downloads/')) continue;
      final parts = entry.key.split('/');
      result.add(
        StoredFile(
          path: entry.key,
          name: parts.last,
          size: entry.value.length,
          modified: _modified[entry.key] ?? DateTime.now(),
          hostId: parts.length > 2 ? parts[2] : '',
        ),
      );
    }
    result.sort((a, b) => b.modified.compareTo(a.modified));
    return result;
  }

  @override
  Future<void> delete(String path) async {
    _files.remove(path);
    _modified.remove(path);
  }

  @override
  Future<int> totalDownloadSize() async =>
      _files.values.fold<int>(0, (sum, bytes) => sum + bytes.length);
}

MockFileStore createFileStore() => MemoryFileStore();