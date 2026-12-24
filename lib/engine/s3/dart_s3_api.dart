/// S3 对象存储 Dart 引擎实现（基于自研纯 Dart [S3Client] + AWS SigV4）。
///
/// 与桌面端 `winssh-service/src/s3_service.rs` 保持完全一致的路径语义与操作契约：
/// - 固定桶模式：`hosts.s3_settings.bucket` 非空，面板 `/` 即该桶根；
/// - 根模式：`hosts.s3_settings.bucket` 为空，面板 `/` 只读列出全部存储桶，
///   点进某桶后面板路径为 `/<bucket>/...`，不支持新建/删除存储桶；
/// - 虚拟目录通过 `/` 分隔符 + `key/` 零字节占位对象实现；
/// - 重命名 = 目标防覆盖检查 + 服务端 CopyObject（RFC 3986 编码）+ DeleteObject；
/// - 支持 SigV4 预签名 GET 外链生成（15m / 1h / 24h / 7d）。
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../../domain/s3.dart';
import '../api.dart';
import 's3_client.dart';
import 's3_signer.dart';

/// S3 面板路径解析结果。
class S3Location {
  const S3Location({required this.bucket, required this.key});

  final String bucket;
  final String key;
}

class DartS3Api implements S3Api {
  const DartS3Api();

  /// 批量删除 / 复制前缀下的最大并发请求数（与桌面端 `BATCH_CONCURRENCY` 同档）。
  static const int batchConcurrency = 8;

  // ── 路径与客户端解析（亦供 DartTransfersApi 复用）────────

  static bool isRootMode(HostRow host) => host.s3Settings.bucket.trim().isEmpty;

  static bool isRootList(HostRow host, String panelPath) =>
      isRootMode(host) && normalizeS3PanelPath(panelPath) == '/';

  /// 解析面板路径为 `(bucket, key)`；`key` 可为空串（桶根）。
  static S3Location locate(HostRow host, String panelPath) {
    final normalized = normalizeS3PanelPath(panelPath);
    final fixed = host.s3Settings.bucket.trim();
    if (fixed.isNotEmpty) {
      final key = normalized == '/' ? '' : normalized.substring(1);
      return S3Location(bucket: fixed, key: key);
    }
    if (normalized == '/') {
      throw const EngineException('账号根目录仅支持浏览存储桶，请先进入某个存储桶');
    }
    final rest = normalized.substring(1);
    final slash = rest.indexOf('/');
    if (slash < 0) {
      return S3Location(bucket: rest, key: '');
    }
    return S3Location(
      bucket: rest.substring(0, slash),
      key: rest.substring(slash + 1),
    );
  }

  /// 解析落到具体对象/前缀的面板路径（拒绝桶根与根模式 `/`）。
  static S3Location locateObject(HostRow host, String panelPath) {
    final loc = locate(host, panelPath);
    if (loc.key.isEmpty) {
      throw const EngineException('不支持在根目录或存储桶层级执行此操作');
    }
    return loc;
  }

  /// 由 [HostRow] 装配一只无状态 [S3Client] 客户端（调用方负责 `close()`）。
  static S3Client clientFor(HostRow host) {
    final endpoint = host.hostname.trim();
    if (endpoint.isEmpty) {
      throw const EngineException('请填写 S3 Endpoint 地址');
    }
    final ParsedS3Endpoint parsed;
    try {
      parsed = parseS3Endpoint(endpoint, region: host.s3Settings.region);
    } on FormatException {
      throw const EngineException('Endpoint 地址格式无效');
    }
    final region = resolveS3Region(
      host.s3Settings.region,
      parsed.normalizedUrl,
    );
    final pathStyle = s3UsesPathStyle(
      host.s3Settings.addressing,
      endpoint: parsed.host,
    );
    try {
      return S3Client(
        endpoint: parsed.host,
        port: parsed.port,
        accessKey: host.user.trim(),
        secretKey: host.password.trim(),
        useSSL: parsed.useSSL,
        region: region,
        pathStyle: pathStyle,
      );
    } catch (e) {
      throw EngineException(describeError(e));
    }
  }

  /// 把任意 S3 / 网络异常压缩为一行清晰可读的错误文案。
  static String describeError(Object error) {
    if (error is EngineException) return error.message;
    if (error is S3AnonymousError) {
      return '匿名连接不支持此操作，请先配置 Access Key 与 Secret Key';
    }
    if (error is S3CancelledException) {
      return '已取消';
    }
    if (error is S3ValidationError) {
      return switch (error.field) {
        'endpoint' => 'Endpoint 地址格式无效',
        'bucket' => '存储桶名称格式无效',
        'port' => 'Endpoint 端口号无效',
        _ => _snippet(error.message),
      };
    }
    if (error is S3HttpException) {
      final status = error.statusCode;
      final code = error.code?.trim();
      final msg = error.message.trim();
      final endpointHint = error.endpoint?.trim();
      final prefix = status > 0 ? 'HTTP $status' : 'S3';
      final suffix = endpointHint != null && endpointHint.isNotEmpty
          ? ' (Endpoint: $endpointHint)'
          : '';
      if (code != null &&
          code.isNotEmpty &&
          msg.isNotEmpty &&
          msg != code) {
        return '$prefix $code: ${_snippet(msg)}$suffix';
      }
      if (code != null && code.isNotEmpty) return '$prefix $code$suffix';
      if (msg.isNotEmpty) return '$prefix: ${_snippet(msg)}$suffix';
      return '$prefix$suffix';
    }
    if (error is SocketException) {
      final detail = error.osError?.message ?? error.message;
      return '无法连接 S3 服务：$detail';
    }
    if (error is HandshakeException) {
      return 'TLS 握手失败：${error.message}';
    }
    if (error is TimeoutException) {
      return '请求超时，请检查网络或 Endpoint';
    }
    if (error is FormatException) {
      return '响应解析失败：${error.message}';
    }
    return _snippet(error.toString());
  }

  static String _snippet(String text) {
    final cleaned = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.length <= 180) return cleaned;
    return '${cleaned.substring(0, 180)}…';
  }

  static String _dirPrefix(String key) => key.isEmpty ? '' : '$key/';

  static String _panelPrefix(HostRow host, String bucket) =>
      isRootMode(host) ? '/$bucket' : '';

  /// RFC 3986 编码 `x-amz-copy-source`（保留 `/` 分隔符，兼容中文/空格/`+`）。
  static String encodeCopySource(String bucket, String key) =>
      s3EncodeCopySource(bucket, key);

  // ── S3Api 实现 ───────────────────────────────────────────

  @override
  Future<S3TestResult> testConnection(HostRow host) async {
    final sw = Stopwatch()..start();
    final client = clientFor(host);
    try {
      final fixedBucket = host.s3Settings.bucket.trim();
      if (fixedBucket.isEmpty) {
        final buckets = await client.listBuckets();
        sw.stop();
        return S3TestResult(
          latencyMs: sw.elapsedMilliseconds,
          bucketCount: buckets.length,
        );
      }
      // 固定桶用 maxKeys=1 的 ListObjectsV2 验证权限与连通性（即使账号无 ListBuckets 权限也能通过）。
      await client.listObjectsV2Page(
        fixedBucket,
        prefix: '',
        delimiter: '/',
        maxKeys: 1,
      );
      sw.stop();
      return S3TestResult(
        latencyMs: sw.elapsedMilliseconds,
        bucket: fixedBucket,
      );
    } catch (e) {
      throw EngineException(describeError(e));
    } finally {
      client.close();
    }
  }

  @override
  Future<List<S3Entry>> list(HostRow host, String panelPath) async {
    final client = clientFor(host);
    try {
      if (isRootList(host, panelPath)) {
        final buckets = await client.listBuckets();
        return buckets
            .map(
              (b) => S3Entry(
                name: b.name,
                path: '/${b.name}',
                bucket: b.name,
                key: '',
                kind: S3EntryKind.bucket,
                modified: b.creationDate,
              ),
            )
            .toList(growable: false);
      }

      final loc = locate(host, panelPath);
      final prefix = _dirPrefix(loc.key);
      final panelPrefix = _panelPrefix(host, loc.bucket);
      final result = await client.listAllObjectsV2(
        loc.bucket,
        prefix: prefix,
        recursive: false,
      );

      final entries = <S3Entry>[];
      final seenDirs = <String>{};

      for (final commonPrefix in result.commonPrefixes) {
        final name = _childName(prefix, commonPrefix);
        if (name == null || !seenDirs.add(name)) continue;
        final trimmedKey = commonPrefix.endsWith('/')
            ? commonPrefix.substring(0, commonPrefix.length - 1)
            : commonPrefix;
        entries.add(
          S3Entry(
            name: name,
            path: '$panelPrefix/$trimmedKey',
            bucket: loc.bucket,
            key: commonPrefix,
            kind: S3EntryKind.dir,
          ),
        );
      }

      for (final obj in result.objects) {
        final key = obj.key;
        if (key.isEmpty || key == prefix) continue;
        final name = _childName(prefix, key);
        if (name == null) continue;
        if (key.endsWith('/')) {
          if (!seenDirs.add(name)) continue;
          final trimmedKey = key.substring(0, key.length - 1);
          entries.add(
            S3Entry(
              name: name,
              path: '$panelPrefix/$trimmedKey',
              bucket: loc.bucket,
              key: key,
              kind: S3EntryKind.dir,
              modified: obj.lastModified,
            ),
          );
        } else {
          entries.add(
            S3Entry(
              name: name,
              path: '$panelPrefix/$key',
              bucket: loc.bucket,
              key: key,
              kind: S3EntryKind.file,
              size: obj.size,
              modified: obj.lastModified,
              etag: obj.etag,
              storageClass: obj.storageClass,
            ),
          );
        }
      }

      return entries;
    } catch (e) {
      throw EngineException(describeError(e));
    } finally {
      client.close();
    }
  }

  static String? _childName(String prefix, String key) {
    if (!key.startsWith(prefix)) return null;
    var rest = key.substring(prefix.length);
    while (rest.endsWith('/')) {
      rest = rest.substring(0, rest.length - 1);
    }
    if (rest.isEmpty || rest.contains('/')) return null;
    return rest;
  }

  @override
  Future<S3ObjectDetail> stat(HostRow host, String panelPath) async {
    final client = clientFor(host);
    try {
      final loc = locateObject(host, panelPath);
      final res = await client.headObject(loc.bucket, loc.key);
      return S3ObjectDetail(
        bucket: loc.bucket,
        key: loc.key,
        size: res.size,
        modified: res.lastModified,
        etag: res.etag,
        contentType: res.contentType,
        storageClass: res.storageClass,
        metadata: res.metadata,
      );
    } catch (e) {
      throw EngineException(describeError(e));
    } finally {
      client.close();
    }
  }

  @override
  Future<void> createDir(HostRow host, String panelPath) async {
    final client = clientFor(host);
    try {
      final loc = locateObject(host, panelPath);
      await client.putObject(loc.bucket, _dirPrefix(loc.key), Uint8List(0));
    } catch (e) {
      throw EngineException(describeError(e));
    } finally {
      client.close();
    }
  }

  @override
  Future<void> rename(
    HostRow host,
    String fromPanelPath,
    String toPanelPath,
  ) async {
    final fromNorm = normalizeS3PanelPath(fromPanelPath);
    final toNorm = normalizeS3PanelPath(toPanelPath);
    if (fromNorm == toNorm) return;
    final client = clientFor(host);
    try {
      final from = locateObject(host, fromNorm);
      final to = locateObject(host, toNorm);
      if (from.bucket != to.bucket) {
        throw const EngineException('不支持跨存储桶重命名');
      }

      // 防覆盖校验（S3 CopyObject 默认默默覆盖，必须先拦住）。
      final targetKind = await _statKind(client, to.bucket, to.key);
      if (targetKind != null) {
        throw const EngineException('目标名称已存在');
      }

      final sourceKind = await _statKind(client, from.bucket, from.key);
      if (sourceKind == null) {
        throw const EngineException('源对象不存在');
      }

      if (sourceKind == _StatKind.file) {
        await client.copyObject(from.bucket, to.key, from.bucket, from.key);
        await client.deleteObject(from.bucket, from.key);
        return;
      }

      // 目录前缀搬迁：先全部复制成功，再删原件。
      final fromPrefix = _dirPrefix(from.key);
      final toPrefix = _dirPrefix(to.key);
      if (to.key.startsWith(fromPrefix)) {
        throw const EngineException('不能将目录移动到自身内部');
      }
      final list = await client.listAllObjectsV2(
        from.bucket,
        prefix: fromPrefix,
        recursive: true,
      );
      final keys = list.objects
          .map((o) => o.key)
          .where((k) => k.isNotEmpty)
          .toList(growable: false);

      await _forEachConcurrent(keys, batchConcurrency, (key) async {
        final targetKey = '$toPrefix${key.substring(fromPrefix.length)}';
        await client.copyObject(from.bucket, targetKey, from.bucket, key);
      });

      await _forEachConcurrent(keys, batchConcurrency, (key) async {
        await client.deleteObject(from.bucket, key);
      });
    } catch (e) {
      throw EngineException(describeError(e));
    } finally {
      client.close();
    }
  }

  @override
  Future<void> remove(HostRow host, S3Entry entry) async {
    if (entry.isBucket) {
      throw const EngineException('不支持删除存储桶');
    }
    final client = clientFor(host);
    try {
      final loc = locateObject(host, entry.path);
      if (entry.isFile) {
        await client.deleteObject(loc.bucket, loc.key);
        return;
      }
      final prefix = _dirPrefix(loc.key);
      final list = await client.listAllObjectsV2(
        loc.bucket,
        prefix: prefix,
        recursive: true,
      );
      final keys = list.objects
          .map((o) => o.key)
          .where((k) => k.isNotEmpty)
          .toList(growable: false);
      if (keys.isEmpty) {
        await client.deleteObject(loc.bucket, prefix);
        return;
      }
      await _forEachConcurrent(keys, batchConcurrency, (key) async {
        await client.deleteObject(loc.bucket, key);
      });
    } catch (e) {
      throw EngineException(describeError(e));
    } finally {
      client.close();
    }
  }

  @override
  Future<String> presignGetUrl(
    HostRow host,
    String panelPath, {
    required Duration expires,
  }) async {
    if (host.user.trim().isEmpty || host.password.trim().isEmpty) {
      throw const EngineException('匿名连接无法生成预签名外链，请先配置 Access Key 与 Secret Key');
    }
    final client = clientFor(host);
    try {
      final loc = locateObject(host, panelPath);
      final secs = expires.inSeconds.clamp(1, 604800);
      return client.presignGetUrl(loc.bucket, loc.key, expiresSeconds: secs);
    } catch (e) {
      throw EngineException(describeError(e));
    } finally {
      client.close();
    }
  }

  // ── 内部工具 ──────────────────────────────────────────────

  static bool _isNotFound(Object error) =>
      error is S3HttpException && error.isNotFound;

  static Future<_StatKind?> _statKind(
    S3Client client,
    String bucket,
    String key,
  ) async {
    if (key.isEmpty) return _StatKind.dir;
    try {
      await client.headObject(bucket, key);
      return _StatKind.file;
    } catch (e) {
      if (!_isNotFound(e)) rethrow;
    }
    final page = await client.listObjectsV2Page(
      bucket,
      prefix: _dirPrefix(key),
      delimiter: '/',
      maxKeys: 1,
    );
    final hasChildren =
        page.objects.isNotEmpty || page.commonPrefixes.isNotEmpty;
    return hasChildren ? _StatKind.dir : null;
  }

  static Future<void> _forEachConcurrent<T>(
    List<T> items,
    int limit,
    Future<void> Function(T item) task,
  ) async {
    if (items.isEmpty) return;
    var next = 0;
    Object? firstError;
    StackTrace? firstStack;

    Future<void> worker() async {
      while (firstError == null) {
        final idx = next++;
        if (idx >= items.length) return;
        try {
          await task(items[idx]);
        } catch (e, st) {
          firstError ??= e;
          firstStack ??= st;
          return;
        }
      }
    }

    final count = items.length < limit ? items.length : limit;
    await Future.wait(List.generate(count, (_) => worker()));
    if (firstError != null) {
      Error.throwWithStackTrace(firstError!, firstStack!);
    }
  }
}

enum _StatKind { file, dir }
