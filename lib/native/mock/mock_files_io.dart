import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'mock_files_base.dart';

/// 真实文件存储（App 私有目录，§6.1：`dataDir/downloads/<hostId>/…`）。
class IoFileStore implements MockFileStore {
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
    for (var i = 1;; i++) {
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

MockFileStore createFileStore() => IoFileStore();