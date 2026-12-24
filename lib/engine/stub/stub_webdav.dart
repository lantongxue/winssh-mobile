/// 离线占位 WebDAV 引擎（仅测试 / 离线预览使用，不触网）。
///
/// 内置多级真实目录与示例文件，完整模拟列目录、元数据 stat、新建目录、
/// 文件/目录重命名（防覆盖）、递归删除、连接测试与字节读写。
library;

import 'dart:convert';
import 'dart:typed_data';

import '../../domain/enums.dart';
import '../../domain/webdav.dart';
import '../api.dart';

class StubWebdavNode {
  StubWebdavNode({
    required this.isDir,
    required this.modified,
    this.created,
    this.bytes,
    this.contentType = 'application/octet-stream',
    this.etag,
  });

  final bool isDir;
  DateTime modified;
  DateTime? created;
  Uint8List? bytes;
  String contentType;
  String? etag;
}

class StubWebdavApi implements WebdavApi {
  StubWebdavApi({Map<String, StubWebdavNode>? initialNodes}) {
    if (initialNodes != null) {
      _nodes.addAll(initialNodes);
    } else {
      _seedDefaults();
    }
  }

  final Map<String, StubWebdavNode> _nodes = {};

  void _seedDefaults() {
    final now = DateTime(2026, 12, 24, 14, 30, 0);
    _nodes['/'] = StubWebdavNode(isDir: true, modified: now);
    _nodes['/documents'] = StubWebdavNode(
      isDir: true,
      modified: now.subtract(const Duration(hours: 1)),
    );
    _nodes['/documents/reports'] = StubWebdavNode(
      isDir: true,
      modified: now.subtract(const Duration(minutes: 40)),
    );
    _nodes['/documents/reports/q4-summary.md'] = StubWebdavNode(
      isDir: false,
      bytes: Uint8List.fromList(utf8.encode('# Q4 Summary\nAll good.\n')),
      modified: now.subtract(const Duration(minutes: 25)),
      created: now.subtract(const Duration(days: 2)),
      contentType: 'text/markdown',
      etag: '"wd-q4-001"',
    );
    _nodes['/documents/reports/archive.zip'] = StubWebdavNode(
      isDir: false,
      bytes: Uint8List(3072),
      modified: now.subtract(const Duration(minutes: 10)),
      contentType: 'application/zip',
      etag: '"wd-zip-002"',
    );
    _nodes['/backups'] = StubWebdavNode(
      isDir: true,
      modified: now.subtract(const Duration(hours: 3)),
    );
    _nodes['/backups/winssh_backup_20261224.wspbak'] = StubWebdavNode(
      isDir: false,
      bytes: Uint8List(2048),
      modified: now.subtract(const Duration(hours: 3)),
      contentType: 'application/octet-stream',
      etag: '"wd-bak-003"',
    );
    _nodes['/README.txt'] = StubWebdavNode(
      isDir: false,
      bytes: Uint8List.fromList(utf8.encode('Welcome to WebDAV\n')),
      modified: now.subtract(const Duration(days: 1)),
      contentType: 'text/plain',
      etag: '"wd-readme-004"',
    );
  }

  Uint8List readBytes(HostRow host, String panelPath) {
    final norm = normalizeWebdavPanelPath(panelPath);
    final node = _nodes[norm];
    if (node == null || node.isDir) {
      throw EngineException('目标路径不存在（HTTP 404）：$norm');
    }
    return node.bytes ?? Uint8List(0);
  }

  void writeBytes(
    HostRow host,
    String panelPath,
    Uint8List bytes, {
    String contentType = 'application/octet-stream',
  }) {
    final norm = normalizeWebdavPanelPath(panelPath);
    final parts = norm.split('/').where((s) => s.isNotEmpty).toList();
    var prefix = '';
    for (var i = 0; i < parts.length - 1; i++) {
      prefix = '$prefix/${parts[i]}';
      _nodes.putIfAbsent(
        prefix,
        () => StubWebdavNode(isDir: true, modified: DateTime.now()),
      );
    }
    _nodes[norm] = StubWebdavNode(
      isDir: false,
      bytes: bytes,
      modified: DateTime.now(),
      contentType: contentType,
      etag: '"stub-${bytes.length}"',
    );
  }

  @override
  Future<WebdavTestResult> testConnection(HostRow host) async {
    if (host.hostname.trim().isEmpty) {
      throw const EngineException('请填写 WebDAV 服务器地址');
    }
    final ParsedWebdavEndpoint parsed;
    try {
      parsed = parseWebdavEndpoint(host.hostname);
    } on FormatException {
      throw const EngineException('WebDAV 服务器地址格式无效');
    }
    final home = webdavHomeWithin(parsed.mount, host.webdavSettings.root);
    final items = await list(host, home);
    final anon = host.user.trim().isEmpty && host.password.isEmpty;
    final auth = host.webdavSettings.auth == WebdavAuthMode.auto
        ? WebdavAuthMode.basic
        : host.webdavSettings.auth;
    return WebdavTestResult(
      latencyMs: 16,
      detectedAuth: auth,
      homePath: home,
      itemCount: items.length,
      anonymous: anon,
    );
  }

  @override
  Future<List<WebdavEntry>> list(HostRow host, String panelPath) async {
    final norm = normalizeWebdavPanelPath(panelPath);
    final prefix = norm == '/' ? '/' : '$norm/';
    final out = <WebdavEntry>[];
    for (final entry in _nodes.entries) {
      final p = entry.key;
      if (p == norm || !p.startsWith(prefix)) continue;
      final rest = p.substring(prefix.length);
      if (rest.isEmpty || rest.contains('/')) continue;
      final node = entry.value;
      out.add(
        WebdavEntry(
          name: rest,
          path: p,
          kind: node.isDir ? WebdavEntryKind.dir : WebdavEntryKind.file,
          size: node.isDir ? 0 : (node.bytes?.length ?? 0),
          modified: node.modified,
          created: node.created,
          contentType: node.contentType,
          etag: node.etag,
        ),
      );
    }
    return out;
  }

  @override
  Future<WebdavEntry> stat(HostRow host, String panelPath) async {
    final norm = normalizeWebdavPanelPath(panelPath);
    final node = _nodes[norm];
    if (node == null) {
      throw const EngineException('目标路径不存在（HTTP 404）');
    }
    final segs = norm.split('/').where((s) => s.isNotEmpty).toList();
    return WebdavEntry(
      name: segs.isEmpty ? '/' : segs.last,
      path: norm,
      kind: node.isDir ? WebdavEntryKind.dir : WebdavEntryKind.file,
      size: node.isDir ? 0 : (node.bytes?.length ?? 0),
      modified: node.modified,
      created: node.created,
      contentType: node.contentType,
      etag: node.etag,
    );
  }

  @override
  Future<bool> exists(HostRow host, String panelPath) async {
    final norm = normalizeWebdavPanelPath(panelPath);
    return _nodes.containsKey(norm);
  }

  @override
  Future<void> createDir(HostRow host, String panelPath) async {
    final norm = normalizeWebdavPanelPath(panelPath);
    if (_nodes.containsKey(norm)) {
      throw const EngineException('同名条目已存在');
    }
    _nodes[norm] = StubWebdavNode(isDir: true, modified: DateTime.now());
  }

  @override
  Future<void> rename(
    HostRow host,
    String fromPanelPath,
    String toPanelPath, {
    bool isDir = false,
  }) async {
    final from = normalizeWebdavPanelPath(fromPanelPath);
    final to = normalizeWebdavPanelPath(toPanelPath);
    if (from == to) return;
    if (_nodes.containsKey(to)) {
      throw const EngineException('目标名称已存在');
    }
    final node = _nodes[from];
    if (node == null) {
      throw const EngineException('源路径不存在（HTTP 404）');
    }
    if (node.isDir && to.startsWith('$from/')) {
      throw const EngineException('不能将目录移动到自身内部');
    }
    final keysToMove = _nodes.keys
        .where((k) => k == from || k.startsWith('$from/'))
        .toList();
    for (final k in keysToMove) {
      final val = _nodes.remove(k)!;
      final nextKey = k == from ? to : '$to${k.substring(from.length)}';
      _nodes[nextKey] = val;
    }
  }

  @override
  Future<void> remove(HostRow host, WebdavEntry entry) async {
    final norm = normalizeWebdavPanelPath(entry.path);
    _nodes.removeWhere((k, _) => k == norm || k.startsWith('$norm/'));
  }

  @override
  Future<WebdavQuota?> readQuota(HostRow host, String panelPath) async {
    return const WebdavQuota(
      usedBytes: 512 * 1024 * 1024,
      availableBytes: 1536 * 1024 * 1024,
    );
  }

  @override
  String absoluteUrl(HostRow host, String panelPath) {
    final parsed = parseWebdavEndpoint(host.hostname);
    final norm = normalizeWebdavPanelPath(panelPath);
    if (norm == '/') return '${parsed.normalizedUrl}/';
    final encoded = norm
        .substring(1)
        .split('/')
        .map(Uri.encodeComponent)
        .join('/');
    return '${parsed.normalizedUrl}/$encoded';
  }
}
