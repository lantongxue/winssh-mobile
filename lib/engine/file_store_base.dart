/// 文件存储接口与共享模型。
library;

import 'dart:io';
import 'package:path_provider/path_provider.dart';

/// 下载/暂存文件存储接口。
abstract interface class FileStore {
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

/// 真实文件存储（App 私有目录，§6.1：`dataDir/downloads/<hostId>/…`）。
class IoFileStore implements FileStore {
  Future<Directory> _downloadsDir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/downloads');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  @override
  Future<String> downloadPath(String hostId, String fileName) async {
    final dir = await _downloadsDir();
    final hostDir = Directory('${dir.path}/$hostId');
    if (!await hostDir.exists()) await hostDir.create(recursive: true);
    final base = '${hostDir.path}/$fileName';
    if (!await File(base).exists()) return base;
    final dot = fileName.lastIndexOf('.');
    final stem = dot > 0 ? fileName.substring(0, dot) : fileName;
    final ext = dot > 0 ? fileName.substring(dot) : '';
    for (var i = 1; ; i++) {
      final candidate = '${hostDir.path}/$stem ($i)$ext';
      if (!await File(candidate).exists()) return candidate;
    }
  }

  @override
  Future<void> writeBytes(String path, List<int> bytes) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
  }

  @override
  Future<List<StoredFile>> listDownloads() async {
    final dir = await _downloadsDir();
    final result = <StoredFile>[];
    await for (final hostDir in dir.list()) {
      if (hostDir is! Directory) continue;
      final hostId = hostDir.uri.pathSegments.last;
      await for (final entity in hostDir.list()) {
        if (entity is! File) continue;
        final stat = await entity.stat();
        result.add(
          StoredFile(
            path: entity.path,
            name: entity.uri.pathSegments.last,
            size: stat.size,
            modified: stat.modified,
            hostId: hostId,
          ),
        );
      }
    }
    result.sort((a, b) => b.modified.compareTo(a.modified));
    return result;
  }

  @override
  Future<void> delete(String path) async {
    final file = File(path);
    if (await file.exists()) await file.delete();
  }

  @override
  Future<int> totalDownloadSize() async {
    final files = await listDownloads();
    return files.fold<int>(0, (sum, f) => sum + f.size);
  }
}

/// 内存文件存储（web 预览 / widget 测试）。
class MemoryFileStore implements FileStore {
  final Map<String, List<int>> _files = {};
  final Map<String, DateTime> _modified = {};

  @override
  Future<String> downloadPath(String hostId, String fileName) async {
    final base = '/downloads/$hostId/$fileName';
    if (!_files.containsKey(base)) return base;
    final dot = fileName.lastIndexOf('.');
    final stem = dot > 0 ? fileName.substring(0, dot) : fileName;
    final ext = dot > 0 ? fileName.substring(dot) : '';
    for (var i = 1; ; i++) {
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

/// 移动端/桌面测试走真实 IO，web 预览走内存。
FileStore createFileStore() => IoFileStore();
