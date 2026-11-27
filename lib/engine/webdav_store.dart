/// WebDAV 客户端：基于 `webdav_client_plus` 封装（design §6.5 P1）。
///
/// 与桌面端 `winssh-webdav` crate 的 `WebdavStore` 同语义：
/// - 构造只装参数、不发请求。
/// - 四个动作：list / write / read / delete。
/// - 副本一律平铺在 root 下。
/// - 认证走 Basic Auth（与桌面端 `reqwest_dav` 同口径）。
///
/// 使用 `webdav_client_plus` 替代初版手写的 PROPFIND / PUT / GET / DELETE
/// XML 解析逻辑，减少协议层维护负担，同时保持对外接口不变。
library;

import 'dart:typed_data';

import 'package:webdav_client_plus/webdav_client_plus.dart';

/// WebDAV 远端存储客户端。
///
/// 副本文件名直接拼在 `root + /` 后面。
/// root 为空时不加 `/` 前缀（落在端点根上）。
class WebdavStore {
  WebdavStore({
    required this.endpoint,
    required this.root,
    required this.username,
    required this.password,
  }) : _client = WebdavClient.basicAuth(
          url: _normalizeEndpoint(endpoint),
          user: username,
          pwd: password,
        );

  /// 服务器完整地址，如 `https://dav.jianguoyun.com/dav/`。
  final String endpoint;

  /// 备份根目录，如 `/winssh_backups`。
  final String root;

  /// 认证用户名。
  final String username;

  /// 认证密码或应用授权码。
  final String password;

  final WebdavClient _client;

  /// root 目录的路径（相对于 endpoint base path）。
  ///
  /// 去掉首尾 `/`，空串代表端点根。
  String get _rootPath {
    var r = root.trim();
    while (r.startsWith('/')) r = r.substring(1);
    while (r.endsWith('/')) r = r.substring(0, r.length - 1);
    return r;
  }

  /// 拼出文件的相对路径（给 WebdavClient 用，相对于 endpoint）。
  ///
  /// WebdavClient 的 path 参数是相对于 base URL 的路径。
  /// root 为空时直接返回 name。
  String _filePath(String name) {
    final r = _rootPath;
    return r.isEmpty ? name : '$r/$name';
  }

  /// 确保备份根目录存在（MKCOL，已存在则忽略）。
  Future<void> ensureRoot() async {
    final r = _rootPath;
    if (r.isEmpty) return;
    await _client.mkdirAll(r);
  }

  /// 列出 root 下直接的那一层文件：`(文件名, 大小)`。
  Future<List<WebdavFile>> list() async {
    final r = _rootPath;
    final files = await _client.readDir(r);
    return files
        .where((f) => !f.isDir) // 只取文件，跳过子目录
        .map((f) => WebdavFile(
              name: f.name,
              size: f.size ?? 0,
              updatedAt: f.modified?.toIso8601String(),
            ))
        .toList();
  }

  /// 写一个副本（同名覆盖）。
  Future<void> write(String name, Uint8List payload) async {
    await _client.write(_filePath(name), payload);
  }

  /// 读回一个副本的全部字节。
  Future<Uint8List> read(String name) async {
    return _client.read(_filePath(name));
  }

  /// 删一个副本。
  Future<void> delete(String name) async {
    await _client.remove(_filePath(name));
  }

  /// 关闭底层客户端。
  void close() {
    // WebdavClient 内部使用 Dio，没有显式 close 方法。
    // Dio 会在 GC 时自动释放资源。
  }

  // ── 内部 ──────────────────────────────────────────────────

  /// 规范化 endpoint URL：去掉尾部的 `/`。
  static String _normalizeEndpoint(String endpoint) {
    final trimmed = endpoint.trim();
    if (trimmed.endsWith('/')) {
      return trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }
}

/// WebDAV 文件元数据。
class WebdavFile {
  const WebdavFile({
    required this.name,
    required this.size,
    this.updatedAt,
  });

  final String name;
  final int size;
  final String? updatedAt;
}
