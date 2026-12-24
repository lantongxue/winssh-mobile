/// WebDAV 浏览器数据模型（与桌面端 `WebdavEntry` / `FileEntry` 口径对齐）。
library;

import '../../domain/enums.dart';

/// WebDAV 条目类型：集合目录 / 文件。
enum WebdavEntryKind { dir, file }

/// WebDAV 文件/目录列表条目与 PROPFIND 元数据。
class WebdavEntry {
  const WebdavEntry({
    required this.name,
    required this.path,
    required this.kind,
    this.size = 0,
    this.modified,
    this.created,
    this.contentType,
    this.etag,
  });

  /// 展示文件名（不含首尾 `/`）。
  final String name;

  /// 规整后的面板路径（相对于端点挂载点，如 `/docs/report.pdf`）。
  final String path;

  final WebdavEntryKind kind;
  final int size;
  final DateTime? modified;
  final DateTime? created;
  final String? contentType;
  final String? etag;

  bool get isDir => kind == WebdavEntryKind.dir;
  bool get isFile => kind == WebdavEntryKind.file;

  /// 文件扩展名（大写，如 `PDF` / `ZIP`；目录或无扩展名返回空串）。
  String get extensionBadge {
    if (!isFile) return '';
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot >= name.length - 1) return '';
    final ext = name.substring(dot + 1).toUpperCase();
    return ext.length > 6 ? ext.substring(0, 6) : ext;
  }
}

/// WebDAV 服务器配额信息（RFC 4331，可选）。
class WebdavQuota {
  const WebdavQuota({
    required this.usedBytes,
    required this.availableBytes,
  });

  final int usedBytes;
  final int availableBytes;

  int? get totalBytes => availableBytes >= 0 ? usedBytes + availableBytes : null;
}

/// WebDAV 连接测试结果。
class WebdavTestResult {
  const WebdavTestResult({
    required this.latencyMs,
    required this.detectedAuth,
    required this.homePath,
    required this.itemCount,
    this.anonymous = false,
  });

  final int latencyMs;
  final WebdavAuthMode detectedAuth;
  final String homePath;
  final int itemCount;
  final bool anonymous;
}
