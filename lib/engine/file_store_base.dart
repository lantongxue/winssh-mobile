/// 文件存储接口与共享模型。
library;

import 'dart:io';
import 'package:path_provider/path_provider.dart';

/// 下载/暂存文件存储接口。
abstract interface class FileStore {
  /// 当前下载根目录绝对路径（用于向用户展示与打开目录）。
  Future<String> downloadsRootPath();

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

/// 真实文件存储：
/// - 桌面端（Windows / macOS / Linux）：优先落系统「下载」目录下的 `WinSSH/<hostId>/`；
/// - Android：优先落外部应用下载目录（`Android/data/<pkg>/files/Download/<hostId>/`）；
/// - iOS / 兜底：`Documents/downloads/<hostId>/`（iOS 启用 `UIFileSharingEnabled` 后可在系统「文件」App 直接查看）；
/// - 列表同时兼容扫描历史 `Documents/downloads`，升级后旧文件不丢失。
class IoFileStore implements FileStore {
  IoFileStore({this.rootDirProvider});

  final Future<Directory> Function()? rootDirProvider;

  Future<Directory> _downloadsDir() async {
    if (rootDirProvider != null) {
      final dir = await rootDirProvider!();
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    }
    Directory? dir;
    if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      try {
        final sysDownloads = await getDownloadsDirectory();
        if (sysDownloads != null) {
          dir = Directory(
            '${sysDownloads.path}${Platform.pathSeparator}WinSSH',
          );
        }
      } catch (_) {}
    } else if (Platform.isAndroid) {
      try {
        final extDownloads = await getDownloadsDirectory();
        if (extDownloads != null) {
          dir = extDownloads;
        }
      } catch (_) {}
    }
    if (dir == null) {
      final docs = await getApplicationDocumentsDirectory();
      dir = Directory('${docs.path}${Platform.pathSeparator}downloads');
    }
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<Directory?> _legacyDownloadsDir() async {
    if (rootDirProvider != null) return null;
    try {
      final docs = await getApplicationDocumentsDirectory();
      return Directory('${docs.path}${Platform.pathSeparator}downloads');
    } catch (_) {
      return null;
    }
  }

  static String _lastSegment(Uri uri) {
    final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    return segs.isEmpty ? '' : segs.last;
  }

  static String _sanitizeSegment(String raw) {
    final cleaned = raw.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    return cleaned.isEmpty ? 'default' : cleaned;
  }

  @override
  Future<String> downloadsRootPath() async => (await _downloadsDir()).path;

  @override
  Future<String> downloadPath(String hostId, String fileName) async {
    final dir = await _downloadsDir();
    final sep = Platform.pathSeparator;
    final safeHost = _sanitizeSegment(hostId);
    final safeName = _sanitizeSegment(fileName);
    final hostDir = Directory('${dir.path}$sep$safeHost');
    if (!await hostDir.exists()) await hostDir.create(recursive: true);
    final base = '${hostDir.path}$sep$safeName';
    if (!await File(base).exists()) return base;
    final dot = safeName.lastIndexOf('.');
    final stem = dot > 0 ? safeName.substring(0, dot) : safeName;
    final ext = dot > 0 ? safeName.substring(dot) : '';
    for (var i = 1; ; i++) {
      final candidate = '${hostDir.path}$sep$stem ($i)$ext';
      if (!await File(candidate).exists()) return candidate;
    }
  }

  @override
  Future<void> writeBytes(String path, List<int> bytes) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
  }

  Future<void> _collectFrom(
    Directory root,
    List<StoredFile> out,
    Set<String> seenPaths,
  ) async {
    if (!await root.exists()) return;
    await for (final entry in root.list()) {
      if (entry is Directory) {
        final hostId = _lastSegment(entry.uri);
        await for (final child in entry.list()) {
          if (child is! File) continue;
          if (!seenPaths.add(child.path)) continue;
          final stat = await child.stat();
          out.add(
            StoredFile(
              path: child.path,
              name: _lastSegment(child.uri),
              size: stat.size,
              modified: stat.modified,
              hostId: hostId,
            ),
          );
        }
      } else if (entry is File) {
        if (!seenPaths.add(entry.path)) continue;
        final stat = await entry.stat();
        out.add(
          StoredFile(
            path: entry.path,
            name: _lastSegment(entry.uri),
            size: stat.size,
            modified: stat.modified,
            hostId: '',
          ),
        );
      }
    }
  }

  @override
  Future<List<StoredFile>> listDownloads() async {
    final primary = await _downloadsDir();
    final legacy = await _legacyDownloadsDir();
    final result = <StoredFile>[];
    final seen = <String>{};
    await _collectFrom(primary, result, seen);
    if (legacy != null && legacy.path != primary.path) {
      await _collectFrom(legacy, result, seen);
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
  Future<String> downloadsRootPath() async => '/downloads';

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
