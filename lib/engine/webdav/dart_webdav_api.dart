/// WebDAV 文件存储 Dart 引擎实现（基于 `webdav_client_plus`）。
///
/// 优先复用成熟 Dart 库 `webdav_client_plus` 完成 RFC 4918 PROPFIND / MKCOL /
/// MOVE / DELETE / GET / PUT、Basic / Digest (RFC 7616) 认证与路径段编码，
/// 并补齐桌面端 `winssh-webdav` / `WebdavService` 的全部工程语义：
/// - `WebdavAuthMode.auto`：通过 `OPTIONS` 探测 `WWW-Authenticate` 及 401
///   Digest 挑战自动回退并缓存，兼容 Basic、Digest 与匿名公开目录；
/// - `allowInvalidCerts`：以局部 `HttpOverrides` 仅对当前客户端放行自签名证书，
///   不污染全局 TLS 校验策略；
/// - 跨域 302 下载直链（Alist / OpenList / Seafile / 挂对象存储的 Nextcloud）：
///   自动剥离认证头跟随 `Location` 流式下载；
/// - Digest 流式上传防 401：先用无正文请求预热 nonce，遇到 stale nonce 或
///   409 缺父目录时自动刷新/补建后重试一次。
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:webdav_client_plus/webdav_client_plus.dart' as wdav;

import '../../domain/enums.dart';
import '../../domain/webdav.dart';
import '../api.dart';

/// 流式下载响应包装（统一 `webdav_client_plus` 响应流与跨域 302 直链流）。
class WebdavDownloadStream {
  const WebdavDownloadStream({
    required this.stream,
    required this.contentLength,
    required this.close,
  });

  final Stream<Uint8List> stream;
  final int? contentLength;
  final void Function() close;
}

class DartWebdavApi implements WebdavApi {
  const DartWebdavApi();

  static const Duration _connectTimeout = Duration(seconds: 20);

  /// 缓存 `Auto` 模式下探测到的认证方式，避免每次点击目录都重复 `OPTIONS`。
  /// Key: `normalizedUrl\0username`。
  static final Map<String, WebdavAuthMode> _autoAuthCache = {};

  /// 清空 `Auto` 认证探测缓存（主机改密或测试隔离时调用）。
  static void clearAuthCache() => _autoAuthCache.clear();

  /// 解析并校验主机端点；非法时抛出可读 [EngineException]。
  static ParsedWebdavEndpoint parseEndpointFor(HostRow host) {
    final raw = host.hostname.trim();
    if (raw.isEmpty) {
      throw const EngineException('请填写 WebDAV 服务器地址');
    }
    try {
      return parseWebdavEndpoint(raw);
    } on FormatException {
      throw const EngineException('WebDAV 服务器地址格式无效');
    }
  }

  /// 计算主机面板起始根目录（自动剥离重复填写的挂载点前缀）。
  static String homePathFor(HostRow host) {
    final parsed = parseEndpointFor(host);
    return webdavHomeWithin(parsed.mount, host.webdavSettings.root);
  }

  /// 把任意 WebDAV / Dio / 网络异常压缩为一行清晰可读的错误文案。
  static String describeError(Object error) {
    if (error is EngineException) return error.message;
    if (error is wdav.WebdavException) {
      final code = error.statusCode;
      if (code != null) {
        return describeStatusCode(code, detail: error.message);
      }
      return _snippet(error.message);
    }
    if (error is wdav.DioException) {
      if (error.type == wdav.DioExceptionType.cancel) {
        return '已取消';
      }
      if (error.type == wdav.DioExceptionType.connectionTimeout ||
          error.type == wdav.DioExceptionType.sendTimeout ||
          error.type == wdav.DioExceptionType.receiveTimeout) {
        return '请求超时，请检查网络或服务器地址';
      }
      if (error.type == wdav.DioExceptionType.badCertificate) {
        return 'TLS 证书校验失败，若为自签名证书可开启「跳过 TLS 证书校验」';
      }
      final inner = error.error;
      if (inner is HandshakeException) {
        return 'TLS 握手失败：${_snippet(inner.message)}（若为自签名证书可开启「跳过 TLS 证书校验」）';
      }
      if (inner is SocketException) {
        final detail = inner.osError?.message ?? inner.message;
        return '无法连接 WebDAV 服务器：$detail';
      }
      final code = error.response?.statusCode;
      if (code != null) {
        return describeStatusCode(code, detail: error.message);
      }
      return _snippet(error.message ?? error.toString());
    }
    if (error is HandshakeException) {
      return 'TLS 握手失败：${_snippet(error.message)}（若为自签名证书可开启「跳过 TLS 证书校验」）';
    }
    if (error is SocketException) {
      final detail = error.osError?.message ?? error.message;
      return '无法连接 WebDAV 服务器：$detail';
    }
    if (error is TimeoutException) {
      return '请求超时，请检查网络或服务器地址';
    }
    if (error is FormatException) {
      return '响应解析失败：${_snippet(error.message)}';
    }
    return _snippet(error.toString());
  }

  static String describeStatusCode(int code, {String? detail}) {
    return switch (code) {
      401 => '认证失败（HTTP 401），请检查用户名、密码或认证方式',
      403 => '无权访问目标路径（HTTP 403）',
      404 => '目标路径不存在（HTTP 404）',
      405 => '服务器不支持该 WebDAV 操作（HTTP 405），请检查端点路径是否指向 WebDAV 挂载点',
      409 => '路径冲突或父目录不存在（HTTP 409）',
      412 => '目标已存在或前置条件不满足（HTTP 412）',
      423 => '目标资源已被锁定（HTTP 423）',
      507 => '服务器存储空间不足（HTTP 507）',
      508 => '服务器检测到目录循环引用（HTTP 508）',
      _ => detail != null && detail.trim().isNotEmpty
          ? 'HTTP $code: ${_snippet(detail)}'
          : '服务器返回异常状态（HTTP $code）',
    };
  }

  static String _snippet(String text) {
    final cleaned = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.length <= 180) return cleaned;
    return '${cleaned.substring(0, 180)}…';
  }

  // ── 客户端构建、TLS 局部放行与自动认证协商 ────────────────

  static bool _isAnonymous(HostRow host) =>
      host.user.trim().isEmpty && host.password.isEmpty;

  static String _cacheKey(ParsedWebdavEndpoint parsed, HostRow host) =>
      '${parsed.normalizedUrl}\u0000${host.user.trim()}';

  static wdav.WebdavOptions _clientOptions() => const wdav.WebdavOptions(
    pathMode: wdav.PathMode.baseRelative,
    connectTimeout: _connectTimeout,
  );

  static wdav.Auth _buildAuth(
    HostRow host,
    WebdavAuthMode mode, {
    String? digestChallenge,
  }) {
    if (_isAnonymous(host)) return const wdav.NoAuth();
    final user = host.user.trim();
    final pwd = host.password;
    return switch (mode) {
      WebdavAuthMode.digest => wdav.DigestAuth(
        user: user,
        pwd: pwd,
        digestParts: wdav.DigestParts(digestChallenge),
      ),
      WebdavAuthMode.basic ||
      WebdavAuthMode.auto => wdav.BasicAuth(user: user, pwd: pwd),
    };
  }

  static wdav.WebdavClient _createClient(
    ParsedWebdavEndpoint parsed,
    wdav.Auth auth,
  ) {
    return wdav.WebdavClient(
      url: parsed.normalizedUrl,
      auth: auth,
      options: _clientOptions(),
    );
  }

  /// 在需要时通过局部 `HttpOverrides` 仅对本次异步调用的 `HttpClient` 放行自签名证书。
  static Future<T> _runWithTls<T>(
    bool allowInvalidCerts,
    Future<T> Function() action,
  ) {
    if (!allowInvalidCerts) return action();
    return HttpOverrides.runWithHttpOverrides(
      action,
      _AllowInvalidCertsHttpOverrides(HttpOverrides.current),
    );
  }

  /// 探测 `WWW-Authenticate` 中的 Digest 挑战头。
  static String? _extractDigestChallenge(List<String>? wwwAuthHeaders) {
    if (wwwAuthHeaders == null || wwwAuthHeaders.isEmpty) return null;
    for (final raw in wwwAuthHeaders) {
      final trimmed = raw.trim();
      if (trimmed.toLowerCase().startsWith('digest ')) {
        return trimmed;
      }
      // 某些网关将多方案拼在同一行：`Basic realm="x", Digest realm="x", nonce="..."`
      final match = RegExp(
        r'(?:^|,\s*)(digest\s+.+)$',
        caseSensitive: false,
      ).firstMatch(trimmed);
      if (match != null) {
        return match.group(1)!.trim();
      }
    }
    return null;
  }

  /// 为指定主机准备一只 `WebdavClient`（含 `Auto` 档的 `OPTIONS` 探测与缓存）。
  static Future<({wdav.WebdavClient client, WebdavAuthMode resolvedMode})>
  _prepareClient(
    HostRow host,
    ParsedWebdavEndpoint parsed, {
    String probePath = '/',
    bool forceProbe = false,
  }) async {
    final allowInvalid = host.webdavSettings.allowInvalidCerts;
    if (_isAnonymous(host)) {
      return (
        client: _createClient(parsed, const wdav.NoAuth()),
        resolvedMode: WebdavAuthMode.auto,
      );
    }

    final configured = host.webdavSettings.auth;
    if (configured != WebdavAuthMode.auto) {
      return (
        client: _createClient(parsed, _buildAuth(host, configured)),
        resolvedMode: configured,
      );
    }

    final key = _cacheKey(parsed, host);
    final cached = forceProbe ? null : _autoAuthCache[key];
    if (cached != null) {
      return (
        client: _createClient(parsed, _buildAuth(host, cached)),
        resolvedMode: cached,
      );
    }

    // 仿桌面端 `detect_auth`：先不带凭据发一次 OPTIONS 探 WWW-Authenticate，
    // 遇到 Digest 挑战直接拿现成 nonce 构造 DigestAuth（绝不先发 Basic 明文）。
    final probeClient = _createClient(parsed, const wdav.NoAuth());
    try {
      await _runWithTls(allowInvalid, () async {
        await probeClient.request<Object?>(
          'OPTIONS',
          target: normalizeWebdavPanelPath(probePath),
          configure: (o) => o.responseType = wdav.ResponseType.plain,
        );
      });
      // OPTIONS 未要求认证，起步走 Basic，真请求若回 401 Digest 仍由外层自动切换。
      return (
        client: _createClient(parsed, _buildAuth(host, WebdavAuthMode.basic)),
        resolvedMode: WebdavAuthMode.basic,
      );
    } on wdav.WebdavException catch (e) {
      if (e.statusCode == 401) {
        final digestHeader = _extractDigestChallenge(
          e.response?.headers[HttpHeaders.wwwAuthenticateHeader],
        );
        if (digestHeader != null) {
          _autoAuthCache[key] = WebdavAuthMode.digest;
          return (
            client: _createClient(
              parsed,
              _buildAuth(
                host,
                WebdavAuthMode.digest,
                digestChallenge: digestHeader,
              ),
            ),
            resolvedMode: WebdavAuthMode.digest,
          );
        }
        _autoAuthCache[key] = WebdavAuthMode.basic;
      }
      return (
        client: _createClient(parsed, _buildAuth(host, WebdavAuthMode.basic)),
        resolvedMode: WebdavAuthMode.basic,
      );
    } catch (_) {
      // 网络错误或服务器不认 OPTIONS：交给真正的业务请求去报准确原因。
      return (
        client: _createClient(parsed, _buildAuth(host, WebdavAuthMode.basic)),
        resolvedMode: WebdavAuthMode.basic,
      );
    }
  }

  /// 执行一次业务动作：自动处理局部 TLS 放行与 `Auto` 档 401 → Digest 透明切换。
  static Future<({T result, WebdavAuthMode authMode})> _execute<T>(
    HostRow host,
    ParsedWebdavEndpoint parsed,
    Future<T> Function(wdav.WebdavClient client) action, {
    String probePath = '/',
    bool forceProbe = false,
  }) async {
    final allowInvalid = host.webdavSettings.allowInvalidCerts;
    final prepared = await _prepareClient(
      host,
      parsed,
      probePath: probePath,
      forceProbe: forceProbe,
    );
    var client = prepared.client;
    var mode = prepared.resolvedMode;

    try {
      final res = await _runWithTls(allowInvalid, () => action(client));
      if (host.webdavSettings.auth == WebdavAuthMode.auto &&
          !_isAnonymous(host)) {
        _autoAuthCache[_cacheKey(parsed, host)] = mode;
      }
      return (result: res, authMode: mode);
    } on wdav.WebdavException catch (e) {
      if (e.statusCode == 401 &&
          host.webdavSettings.auth == WebdavAuthMode.auto &&
          !_isAnonymous(host)) {
        final digestHeader = _extractDigestChallenge(
          e.response?.headers[HttpHeaders.wwwAuthenticateHeader],
        );
        if (digestHeader != null && mode != WebdavAuthMode.digest) {
          mode = WebdavAuthMode.digest;
          _autoAuthCache[_cacheKey(parsed, host)] = mode;
          client = _createClient(
            parsed,
            _buildAuth(host, mode, digestChallenge: digestHeader),
          );
          final res = await _runWithTls(allowInvalid, () => action(client));
          return (result: res, authMode: mode);
        }
        // 缓存可能过期，清掉下次重探。
        _autoAuthCache.remove(_cacheKey(parsed, host));
      }
      rethrow;
    }
  }

  // ── 条目折算 ──────────────────────────────────────────────

  static String _entryPanelPath(
    ParsedWebdavEndpoint parsed,
    String reportedPath,
  ) {
    final trimmed = reportedPath.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return webdavPanelOfHref(parsed.mount, trimmed);
    }
    return normalizeWebdavPanelPath(trimmed);
  }

  static WebdavEntry _toEntry(
    ParsedWebdavEndpoint parsed,
    wdav.WebdavFile file,
  ) {
    final entryPath = _entryPanelPath(parsed, file.path);
    final segs = entryPath.split('/').where((s) => s.isNotEmpty).toList();
    final name = segs.isNotEmpty
        ? segs.last
        : (file.name.trim().isNotEmpty ? file.name.trim() : '/');
    return WebdavEntry(
      name: name,
      path: entryPath,
      kind: file.isDir ? WebdavEntryKind.dir : WebdavEntryKind.file,
      size: file.isDir ? 0 : (file.size ?? 0).clamp(0, 1 << 62),
      modified: file.modified,
      created: file.created,
      contentType: file.mimeType,
      etag: file.eTag,
    );
  }

  // ── WebdavApi 实现 ────────────────────────────────────────

  @override
  Future<WebdavTestResult> testConnection(HostRow host) async {
    final sw = Stopwatch()..start();
    final parsed = parseEndpointFor(host);
    final home = webdavHomeWithin(parsed.mount, host.webdavSettings.root);
    try {
      final exec = await _execute(
        host,
        parsed,
        (client) => client.readDir(home),
        probePath: home,
        forceProbe: true,
      );
      sw.stop();
      final items = exec.result
          .map((f) => _toEntry(parsed, f))
          .where((e) => e.path != home)
          .toList(growable: false);
      return WebdavTestResult(
        latencyMs: sw.elapsedMilliseconds,
        detectedAuth: exec.authMode,
        homePath: home,
        itemCount: items.length,
        anonymous: _isAnonymous(host),
      );
    } catch (e) {
      throw EngineException(describeError(e));
    }
  }

  @override
  Future<List<WebdavEntry>> list(HostRow host, String panelPath) async {
    final parsed = parseEndpointFor(host);
    final norm = normalizeWebdavPanelPath(panelPath);
    try {
      final exec = await _execute(
        host,
        parsed,
        (client) => client.readDir(norm),
        probePath: norm,
      );
      final seen = <String>{};
      final out = <WebdavEntry>[];
      for (final file in exec.result) {
        final entry = _toEntry(parsed, file);
        if (entry.path == norm) continue;
        if (!seen.add(entry.path)) continue;
        out.add(entry);
      }
      return out;
    } catch (e) {
      throw EngineException(describeError(e));
    }
  }

  @override
  Future<WebdavEntry> stat(HostRow host, String panelPath) async {
    final parsed = parseEndpointFor(host);
    final norm = normalizeWebdavPanelPath(panelPath);
    try {
      final exec = await _execute(
        host,
        parsed,
        (client) => client.readProps(norm),
        probePath: norm,
      );
      final file = exec.result;
      if (file == null) {
        throw const EngineException('目标路径不存在（HTTP 404）');
      }
      return _toEntry(parsed, file);
    } catch (e) {
      throw EngineException(describeError(e));
    }
  }

  @override
  Future<bool> exists(HostRow host, String panelPath) async {
    final parsed = parseEndpointFor(host);
    final norm = normalizeWebdavPanelPath(panelPath);
    try {
      final exec = await _execute(
        host,
        parsed,
        (client) => client.readProps(norm),
        probePath: norm,
      );
      return exec.result != null;
    } on wdav.WebdavException catch (e) {
      if (e.statusCode == 404) return false;
      throw EngineException(describeError(e));
    } catch (e) {
      throw EngineException(describeError(e));
    }
  }

  @override
  Future<void> createDir(HostRow host, String panelPath) async {
    final parsed = parseEndpointFor(host);
    final norm = normalizeWebdavPanelPath(panelPath);
    if (norm == '/') {
      throw const EngineException('无法在根目录路径上新建目录');
    }
    try {
      if (await exists(host, norm)) {
        throw const EngineException('同名条目已存在');
      }
      await _execute(
        host,
        parsed,
        (client) => client.mkdir(norm),
        probePath: _parentOf(norm),
      );
    } catch (e) {
      throw EngineException(describeError(e));
    }
  }

  @override
  Future<void> rename(
    HostRow host,
    String fromPanelPath,
    String toPanelPath, {
    bool isDir = false,
  }) async {
    final fromNorm = normalizeWebdavPanelPath(fromPanelPath);
    final toNorm = normalizeWebdavPanelPath(toPanelPath);
    if (fromNorm == toNorm) return;
    if (fromNorm == '/' || toNorm == '/') {
      throw const EngineException('不支持重命名根目录');
    }
    if (isDir && toNorm.startsWith('$fromNorm/')) {
      throw const EngineException('不能将目录移动到自身内部');
    }
    final parsed = parseEndpointFor(host);
    try {
      if (await exists(host, toNorm)) {
        throw const EngineException('目标名称已存在');
      }
      final fromTarget = isDir ? '$fromNorm/' : fromNorm;
      final toTarget = isDir ? '$toNorm/' : toNorm;
      await _execute(
        host,
        parsed,
        (client) => client.rename(fromTarget, toTarget, overwrite: false),
        probePath: _parentOf(fromNorm),
      );
    } catch (e) {
      throw EngineException(describeError(e));
    }
  }

  @override
  Future<void> remove(HostRow host, WebdavEntry entry) async {
    final norm = normalizeWebdavPanelPath(entry.path);
    if (norm == '/') {
      throw const EngineException('不支持删除根目录');
    }
    final parsed = parseEndpointFor(host);
    try {
      final target = entry.isDir ? '$norm/' : norm;
      await _execute(
        host,
        parsed,
        (client) => client.remove(target),
        probePath: _parentOf(norm),
      );
    } catch (e) {
      throw EngineException(describeError(e));
    }
  }

  @override
  Future<WebdavQuota?> readQuota(HostRow host, String panelPath) async {
    final parsed = parseEndpointFor(host);
    final norm = normalizeWebdavPanelPath(panelPath);
    try {
      final exec = await _execute(
        host,
        parsed,
        (client) => client.quotaBytes(path: norm),
        probePath: norm,
      );
      final (used, avail) = exec.result;
      return WebdavQuota(usedBytes: used, availableBytes: avail);
    } catch (_) {
      return null;
    }
  }

  @override
  String absoluteUrl(HostRow host, String panelPath) {
    final parsed = parseEndpointFor(host);
    final norm = normalizeWebdavPanelPath(panelPath);
    final client = _createClient(parsed, const wdav.NoAuth());
    return client.absoluteUrl(norm);
  }

  // ── 流式传输桥接（供 DartTransfersApi 复用）────────────────

  /// 打开一条流式下载通道（支持 Digest 协商、取消与跨域 302 直链自动剥凭据跟随）。
  static Future<WebdavDownloadStream> openDownloadStream(
    HostRow host,
    String panelPath, {
    wdav.CancelToken? cancelToken,
  }) async {
    final parsed = parseEndpointFor(host);
    final norm = normalizeWebdavPanelPath(panelPath);
    final allowInvalid = host.webdavSettings.allowInvalidCerts;

    try {
      final exec = await _execute(
        host,
        parsed,
        (client) async {
          try {
            final resp = await client.readStream(
              norm,
              cancelToken: cancelToken,
            );
            final body = resp.data!;
            final clRaw = resp.headers.value(HttpHeaders.contentLengthHeader);
            final cl = clRaw == null ? null : int.tryParse(clRaw);
            return WebdavDownloadStream(
              stream: body.stream,
              contentLength: cl,
              close: () {
                if (cancelToken != null && !cancelToken.isCancelled) {
                  cancelToken.cancel('closed');
                }
              },
            );
          } on wdav.WebdavException catch (e) {
            // 跨域 302/301/307/308 下载直链（Alist / Seafile / Nextcloud+OSS）：
            // 剥离认证头，以独立 HttpClient 直接流式拉取目标直链。
            final location = _crossOriginLocation(e, client.absoluteUrl(norm));
            if (location == null) rethrow;
            return _openRedirectDownloadStream(
              location,
              allowInvalidCerts: allowInvalid,
              cancelToken: cancelToken,
            );
          }
        },
        probePath: _parentOf(norm),
      );
      return exec.result;
    } catch (e) {
      throw EngineException(describeError(e));
    }
  }

  /// 流式上传一个暂存文件到目标面板路径（不把大文件读入内存）。
  ///
  /// - 若走 Digest 认证且尚无 nonce，先以轻量请求预热挑战，避免流式 PUT 遇 401 不可重放；
  /// - 若遇到 401（Auto 首次遇 Digest 或 stale nonce）或 409（缺父目录），自动处理并用
  ///   全新的 `file.openRead()` 重试一次。
  static Future<void> uploadFileStream(
    HostRow host,
    String panelPath,
    File file,
    int fileSize, {
    void Function(int sent)? onProgress,
    wdav.CancelToken? cancelToken,
  }) async {
    final parsed = parseEndpointFor(host);
    final norm = normalizeWebdavPanelPath(panelPath);
    final parent = _parentOf(norm);
    final allowInvalid = host.webdavSettings.allowInvalidCerts;

    try {
      final prepared = await _prepareClient(host, parsed, probePath: parent);
      var client = prepared.client;
      var mode = prepared.resolvedMode;

      // Digest 模式在发流式正文前确保已有 nonce（webdav_client_plus 无法重放 Stream）。
      if (client.auth is wdav.DigestAuth &&
          ((client.auth as wdav.DigestAuth).nonce?.isEmpty ?? true)) {
        await _primeDigestNonce(
          client,
          parent,
          allowInvalidCerts: allowInvalid,
          cancelToken: cancelToken,
        );
      }

      Future<void> sendOnce() async {
        final resp = await _runWithTls(allowInvalid, () {
          return client.request<Object?>(
            'PUT',
            target: norm,
            data: file.openRead(),
            headers: <String, dynamic>{
              HttpHeaders.contentLengthHeader: fileSize.toString(),
              HttpHeaders.contentTypeHeader: 'application/octet-stream',
            },
            configure: (o) => o.responseType = wdav.ResponseType.plain,
            onSendProgress: (sent, _) => onProgress?.call(sent),
            cancelToken: cancelToken,
          );
        });
        final status = resp.statusCode ?? 0;
        if (status == 200 || status == 201 || status == 204) {
          return;
        }
        throw wdav.WebdavException.fromResponse(resp);
      }

      try {
        await sendOnce();
        if (host.webdavSettings.auth == WebdavAuthMode.auto &&
            !_isAnonymous(host)) {
          _autoAuthCache[_cacheKey(parsed, host)] = mode;
        }
      } on wdav.WebdavException catch (e) {
        if (e.statusCode == 401 && !_isAnonymous(host)) {
          final digestHeader = _extractDigestChallenge(
            e.response?.headers[HttpHeaders.wwwAuthenticateHeader],
          );
          final canRetryDigest =
              digestHeader != null &&
              (host.webdavSettings.auth == WebdavAuthMode.auto ||
                  host.webdavSettings.auth == WebdavAuthMode.digest);
          if (canRetryDigest) {
            mode = WebdavAuthMode.digest;
            if (host.webdavSettings.auth == WebdavAuthMode.auto) {
              _autoAuthCache[_cacheKey(parsed, host)] = mode;
            }
            client = _createClient(
              parsed,
              _buildAuth(host, mode, digestChallenge: digestHeader),
            );
            await sendOnce();
            return;
          }
          if (host.webdavSettings.auth == WebdavAuthMode.auto) {
            _autoAuthCache.remove(_cacheKey(parsed, host));
          }
          rethrow;
        }
        if (e.statusCode == 409 && parent != '/') {
          await _runWithTls(
            allowInvalid,
            () => client.mkdirAll(parent, cancelToken: cancelToken),
          );
          await sendOnce();
          return;
        }
        rethrow;
      }
    } catch (e) {
      throw EngineException(describeError(e));
    }
  }

  static Future<void> _primeDigestNonce(
    wdav.WebdavClient client,
    String targetPath, {
    required bool allowInvalidCerts,
    wdav.CancelToken? cancelToken,
  }) async {
    try {
      await _runWithTls(allowInvalidCerts, () async {
        await client.readProps(targetPath, cancelToken: cancelToken);
      });
    } on wdav.WebdavException catch (e) {
      // 404/405 表示已通过认证协商，nonce 已落到 client.auth；401 则让后续逻辑报错。
      if (e.statusCode == 401) rethrow;
    }
  }

  static String _parentOf(String normPath) {
    if (normPath == '/') return '/';
    final idx = normPath.lastIndexOf('/');
    return idx <= 0 ? '/' : normPath.substring(0, idx);
  }

  static Uri? _crossOriginLocation(
    wdav.WebdavException<Object?> e,
    String fallbackUrl,
  ) {
    if (!const {301, 302, 303, 307, 308}.contains(e.statusCode)) return null;
    final locations = e.response?.headers[HttpHeaders.locationHeader];
    if (locations == null || locations.isEmpty) return null;
    final requestUri =
        e.response?.requestOptions.uri ?? Uri.parse(fallbackUrl);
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

  static Future<WebdavDownloadStream> _openRedirectDownloadStream(
    Uri target, {
    required bool allowInvalidCerts,
    wdav.CancelToken? cancelToken,
  }) async {
    final http = HttpClient()..connectionTimeout = _connectTimeout;
    if (allowInvalidCerts) {
      http.badCertificateCallback = (_, _, _) => true;
    }
    cancelToken?.whenCancel.then((_) => http.close(force: true)).ignore();

    try {
      final request = await http.getUrl(target);
      request.followRedirects = true;
      request.maxRedirects = 10;
      final response = await request.close();
      final status = response.statusCode;
      if (status != HttpStatus.ok && status != HttpStatus.partialContent) {
        await response.drain<void>();
        http.close(force: true);
        throw wdav.WebdavException(
          message: 'WebDAV redirect download failed',
          statusCode: status,
          statusMessage: response.reasonPhrase,
        );
      }
      final cl = response.contentLength >= 0 ? response.contentLength : null;
      final controller = StreamController<Uint8List>();
      final sub = response.listen(
        (chunk) {
          controller.add(
            chunk is Uint8List ? chunk : Uint8List.fromList(chunk),
          );
        },
        onError: (Object err, StackTrace st) {
          if (!controller.isClosed) controller.addError(err, st);
          http.close(force: true);
        },
        onDone: () {
          if (!controller.isClosed) controller.close();
          http.close();
        },
        cancelOnError: true,
      );
      controller.onCancel = () async {
        await sub.cancel();
        http.close(force: true);
      };
      return WebdavDownloadStream(
        stream: controller.stream,
        contentLength: cl,
        close: () {
          unawaited(sub.cancel());
          if (!controller.isClosed) unawaited(controller.close());
          http.close(force: true);
        },
      );
    } catch (_) {
      http.close(force: true);
      rethrow;
    }
  }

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
}

/// 局部自签名证书放行器（仅作用于当前 `runWithHttpOverrides` 区间内创建的 `HttpClient`）。
class _AllowInvalidCertsHttpOverrides extends HttpOverrides {
  _AllowInvalidCertsHttpOverrides(this._previous);

  final HttpOverrides? _previous;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = _previous != null
        ? _previous.createHttpClient(context)
        : super.createHttpClient(context);
    client.badCertificateCallback = (_, _, _) => true;
    return client;
  }
}
