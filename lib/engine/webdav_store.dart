/// WebDAV 客户端：基于 `webdav_client_plus` 封装（design §6.5 P1）。
///
/// 与桌面端 `winssh-webdav` crate 的 `WebdavStore` 同语义：
/// - 构造只装参数、不发请求。
/// - 四个动作：list / write / read / delete。
/// - 副本一律平铺在 root 下。
/// - 认证走 Basic Auth（与桌面端 `reqwest_dav` 同口径）。
/// - read 对跨域 302 下载直链按桌面端 reqwest 的默认策略跟随
///   （见 [WebdavStore.read]）。
///
/// 使用 `webdav_client_plus` 替代初版手写的 PROPFIND / PUT / GET / DELETE
/// XML 解析逻辑，减少协议层维护负担，同时保持对外接口不变。
library;

import 'dart:io';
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
    while (r.startsWith('/')) {
      r = r.substring(1);
    }
    while (r.endsWith('/')) {
      r = r.substring(0, r.length - 1);
    }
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
        .map(
          (f) => WebdavFile(
            name: f.name,
            size: f.size ?? 0,
            updatedAt: f.modified?.toIso8601String(),
          ),
        )
        .toList();
  }

  /// 写一个副本（同名覆盖）。
  Future<void> write(String name, Uint8List payload) async {
    await _client.write(_filePath(name), payload);
  }

  /// 读回一个副本的全部字节。
  ///
  /// 部分 WebDAV 网关（Seafile、Alist、挂对象存储的 Nextcloud 等）对 GET
  /// 不在本响应里回文件，而是 302 到对象存储 / CDN 的直链。跨域时
  /// `webdav_client_plus` 不自动跟随（带 Basic 凭据跳到别的域会泄露口令），
  /// 把裸 302 抛出来。桌面端 reqwest 默认跟随、跨域剥凭据，这里补齐同语义：
  /// 取 `Location` 自己再 GET 一次。
  Future<Uint8List> read(String name) async {
    final path = _filePath(name);
    try {
      return await _client.read(path);
    } on WebdavException catch (e) {
      final location = _crossOriginLocation(e, path);
      if (location == null) rethrow;
      return _readLocation(location);
    }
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

  /// 从 302 异常里取出要接管的下载直链。
  ///
  /// 只接管跨域重定向：同源的库自己会跟，能走到这里说明是被它的安全策略
  /// 拒绝的（跨域 + Basic 凭据）。拿不到 Location、目标不是 http(s)、
  /// 或其实是同源时返回 null，把原错误交回上层。
  Uri? _crossOriginLocation(WebdavException e, String path) {
    if (!const {301, 302, 303, 307, 308}.contains(e.statusCode)) return null;
    final locations = e.response?.headers[HttpHeaders.locationHeader];
    if (locations == null || locations.isEmpty) return null;
    final requestUri =
        e.response?.requestOptions.uri ?? Uri.parse(_client.absoluteUrl(path));
    final Uri target;
    try {
      target = requestUri.resolve(locations.first);
    } on FormatException {
      return null;
    }
    if (target.scheme != 'http' && target.scheme != 'https') return null;
    if (_sameOrigin(requestUri, target)) return null;
    return target;
  }

  /// 直接 GET 下载直链。
  ///
  /// 用 `dart:io` 的 [HttpClient] 跟随后续重定向：它按 RFC 6454 只在同源时
  /// 转发 Authorization / Cookie，跨域跳转自动剥掉（与桌面端 reqwest 的
  /// `remove_sensitive_headers` 同口径）。首个直链本身是跨域的，不带凭据。
  Future<Uint8List> _readLocation(Uri target) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 30);
    try {
      final request = await client.getUrl(target);
      request.followRedirects = true;
      request.maxRedirects = 10; // 同桌面端 reqwest 的默认上限
      final response = await request.close();
      final status = response.statusCode;
      if (status != HttpStatus.ok && status != HttpStatus.partialContent) {
        await response.drain<void>();
        throw WebdavException(
          message: 'WebDAV operation failed',
          statusCode: status,
          statusMessage: response.reasonPhrase,
        );
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response) {
        builder.add(chunk);
      }
      return builder.takeBytes();
    } finally {
      client.close(force: true);
    }
  }

  /// 同源判断（scheme + host + 有效端口），与库内部口径一致。
  static bool _sameOrigin(Uri a, Uri b) {
    int port(Uri uri) => uri.hasPort
        ? uri.port
        : switch (uri.scheme.toLowerCase()) {
            'https' => 443,
            'http' => 80,
            _ => 0,
          };
    return a.scheme.toLowerCase() == b.scheme.toLowerCase() &&
        a.host.toLowerCase() == b.host.toLowerCase() &&
        port(a) == port(b);
  }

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
  const WebdavFile({required this.name, required this.size, this.updatedAt});

  final String name;
  final int size;
  final String? updatedAt;
}
