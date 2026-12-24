/// 纯 Dart 多云 S3 对象存储协议客户端（基于 `dart:io` `HttpClient` + `s3_signer.dart`）。
///
/// 替代早年 vendored `third_party/minio`，统一对接所有支持 S3 REST + SigV4 的云商与自建服务：
/// - 阿里云 OSS（Virtual-Hosted-Style）
/// - 腾讯云 COS（Virtual-Hosted-Style）
/// - 七牛云 Kodo（Virtual-Hosted-Style）
/// - Amazon S3 / Cloudflare R2 / 华为云 OBS / Backblaze B2
/// - MinIO / Ceph RGW / RustFS（Path-Style / 自定义端口）
///
/// 设计要点：
/// - 发送到网络的 URI 路径、Host、查询串与 SigV4 签名输入 100% 同源，杜绝路径/编码/空根路径错位；
/// - 全部已知长度载荷计算真实 SHA-256（拒绝 `aws-chunked`），显式写 `Content-Length`；
/// - 禁用 `autoUncompress` 与自动跟随重定向，防止下载 `.gz` 损坏与跨 Host 重定向破坏签名；
/// - 内置可中断传输令牌 [S3CancelToken] 与平滑上传进度回调。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:xml/xml.dart';

import 's3_signer.dart';

// ── 异常层次 ─────────────────────────────────────────────────

/// S3 客户端基础异常。
class S3ClientError implements Exception {
  const S3ClientError(this.message);

  final String message;

  @override
  String toString() => 'S3ClientError: $message';
}

/// 匿名连接调用了需要签名凭证的接口（如生成预签名外链）。
class S3AnonymousError extends S3ClientError {
  const S3AnonymousError([
    super.message = 'Anonymous requests are not supported for this operation',
  ]);
}

/// 参数校验失败（Endpoint / 端口 / 桶名 / 对象名 / 有效期非法）。
class S3ValidationError extends S3ClientError {
  const S3ValidationError(super.message, {this.field});

  final String? field;
}

/// 传输任务已被 [S3CancelToken] 主动取消。
class S3CancelledException extends S3ClientError {
  const S3CancelledException([super.message = 'Transfer cancelled']);
}

/// S3 服务端返回的 HTTP 错误响应（兼容 AWS / 阿里云 OSS / 腾讯云 COS / MinIO XML 错误体）。
class S3HttpException extends S3ClientError {
  const S3HttpException({
    required this.statusCode,
    this.code,
    String? message,
    this.endpoint,
    this.requestId,
    this.rawBody,
  }) : super(message ?? code ?? 'HTTP $statusCode');

  final int statusCode;
  final String? code;
  final String? endpoint;
  final String? requestId;
  final String? rawBody;

  bool get isNotFound =>
      statusCode == 404 || code == 'NoSuchKey' || code == 'NotFound';

  @override
  String toString() {
    final parts = <String>['HTTP $statusCode'];
    if (code != null && code!.isNotEmpty) parts.add(code!);
    if (message.isNotEmpty && message != code) parts.add(message);
    if (endpoint != null && endpoint!.isNotEmpty) {
      parts.add('(Endpoint: $endpoint)');
    }
    return parts.join(' ');
  }
}

// ── 可取消传输令牌 ───────────────────────────────────────────

/// 用于随时中止正在进行中的 S3 上传或下载请求。
class S3CancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = [];

  bool get isCancelled => _cancelled;

  void _addListener(void Function() cb) {
    if (_cancelled) {
      cb();
      return;
    }
    _listeners.add(cb);
  }

  void _removeListener(void Function() cb) {
    _listeners.remove(cb);
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final copy = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final cb in copy) {
      try {
        cb();
      } catch (_) {}
    }
  }
}

// ── 协议层数据模型 ───────────────────────────────────────────

/// `ListBuckets` 返回的单条存储桶信息。
class S3BucketInfo {
  const S3BucketInfo({
    required this.name,
    this.creationDate,
    this.location,
    this.extranetEndpoint,
  });

  final String name;
  final DateTime? creationDate;
  final String? location;
  final String? extranetEndpoint;
}

/// `ListObjectsV2` 返回的单条对象摘要。
class S3ObjectSummary {
  const S3ObjectSummary({
    required this.key,
    required this.size,
    this.lastModified,
    this.etag,
    this.storageClass,
  });

  final String key;
  final int size;
  final DateTime? lastModified;
  final String? etag;
  final String? storageClass;
}

/// `ListObjectsV2` 单页或聚合后的结果。
class S3ListPage {
  const S3ListPage({
    required this.objects,
    required this.commonPrefixes,
    this.isTruncated = false,
    this.nextContinuationToken,
  });

  final List<S3ObjectSummary> objects;
  final List<String> commonPrefixes;
  final bool isTruncated;
  final String? nextContinuationToken;
}

/// `HeadObject` 元数据结果。
class S3HeadResult {
  const S3HeadResult({
    required this.size,
    this.lastModified,
    this.etag,
    this.contentType,
    this.storageClass,
    this.metadata = const {},
  });

  final int size;
  final DateTime? lastModified;
  final String? etag;
  final String? contentType;
  final String? storageClass;
  final Map<String, String> metadata;
}

/// 分片上传完成时的分片记录。
class S3CompletedPart {
  const S3CompletedPart({required this.partNumber, required this.etag});

  final int partNumber;
  final String etag;
}

/// `GetObject` 流式下载句柄（流读完或取消时自动关闭独立 `HttpClient`）。
class S3DownloadStream {
  const S3DownloadStream({
    required this.stream,
    this.contentLength,
    this.etag,
    this.contentType,
    required this._onClose,
  });

  final Stream<List<int>> stream;
  final int? contentLength;
  final String? etag;
  final String? contentType;
  final void Function() _onClose;

  void close() => _onClose();
}

/// 解析后的请求目标（确保 wire 请求与 SigV4 签名使用完全相同的 host/path/query）。
class S3RequestTarget {
  const S3RequestTarget({
    required this.scheme,
    required this.hostHeader,
    required this.canonicalUri,
    required this.queryEntries,
    required this.canonicalQuery,
    required this.uri,
  });

  final String scheme;
  final String hostHeader;
  final String canonicalUri;
  final List<MapEntry<String, String>> queryEntries;
  final String canonicalQuery;
  final Uri uri;
}

// ── 核心 S3 客户端 ───────────────────────────────────────────

/// 纯 Dart S3 REST + SigV4 客户端。
class S3Client {
  S3Client({
    required String endpoint,
    int? port,
    required this.accessKey,
    required this.secretKey,
    this.useSSL = true,
    required this.region,
    this.pathStyle = false,
    this.sessionToken,
    this.connectionTimeout = const Duration(seconds: 20),
    this.userAgent = 'WinSSH-Mobile/1.0 (S3-SigV4)',
    this._httpClientFactory,
  }) : endpointHost = endpoint.trim().toLowerCase(),
       port = _normalizePort(port, useSSL) {
    if (!_isValidHost(endpointHost)) {
      throw S3ValidationError(
        'Invalid S3 endpoint host: $endpoint',
        field: 'endpoint',
      );
    }
    if (this.port != null && (this.port! < 1 || this.port! > 65535)) {
      throw S3ValidationError(
        'Invalid S3 endpoint port: ${this.port}',
        field: 'port',
      );
    }
  }

  /// 标准化后的主机名（不含 scheme 与端口，全小写）。
  final String endpointHost;

  /// 非默认端口（HTTPS 443 / HTTP 80 规整为 null）。
  final int? port;
  final bool useSSL;
  final String accessKey;
  final String secretKey;
  final String region;
  final bool pathStyle;
  final String? sessionToken;
  final Duration connectionTimeout;
  final String userAgent;
  final HttpClient Function()? _httpClientFactory;

  HttpClient? _sharedHttp;
  bool _closed = false;

  String get scheme => useSSL ? 'https' : 'http';
  bool get isAnonymous => accessKey.isEmpty || secretKey.isEmpty;

  static int? _normalizePort(int? port, bool useSSL) {
    if (port == null || port == 0) return null;
    if ((useSSL && port == 443) || (!useSSL && port == 80)) return null;
    return port;
  }

  static bool _isValidHost(String host) {
    if (host.isEmpty || host.length > 255) return false;
    if (host.startsWith('[') && host.endsWith(']')) {
      return host.length > 2 && !host.contains(' ');
    }
    if (host.startsWith('.') ||
        host.endsWith('.') ||
        host.startsWith('-') ||
        host.endsWith('-')) {
      return false;
    }
    return !RegExp(r'[\s/?#@:\\]').hasMatch(host);
  }

  static void validateBucketName(String bucket) {
    if (bucket.length < 3 ||
        bucket.length > 63 ||
        bucket.contains('..') ||
        RegExp(r'^\d+\.\d+\.\d+\.\d+$').hasMatch(bucket) ||
        !RegExp(r'^[a-z0-9][a-z0-9.-]+[a-z0-9]$').hasMatch(bucket)) {
      throw S3ValidationError('Invalid bucket name: $bucket', field: 'bucket');
    }
  }

  static void validateObjectKey(String key) {
    if (key.isEmpty || utf8.encode(key).length > 1024) {
      throw S3ValidationError('Invalid object key: $key', field: 'key');
    }
  }

  /// 避免用户把云商桶域名（如 `my-bucket.oss-cn-hangzhou.aliyuncs.com`）直接填入 Endpoint
  /// 且同时在 Bucket 栏填写了同名桶时，被拼成 `my-bucket.my-bucket.oss-...`。
  static bool _hostAlreadyContainsCloudBucket(String host, String bucket) {
    final prefix = '${bucket.toLowerCase()}.';
    if (!host.startsWith(prefix)) return false;
    final rest = host.substring(prefix.length);
    return (rest.endsWith('.aliyuncs.com') && rest.startsWith('oss-')) ||
        (rest.endsWith('.myqcloud.com') && rest.startsWith('cos.')) ||
        (rest.endsWith('.myhuaweicloud.com') && rest.startsWith('obs.'));
  }

  /// 构造单次请求的精确目标（hostHeader + canonicalUri + canonicalQuery + Uri）。
  S3RequestTarget buildRequestTarget({
    String? bucket,
    String? key,
    Map<String, String>? queryParams,
  }) {
    var host = endpointHost;
    final segments = <String>[];

    if (bucket != null && bucket.isNotEmpty) {
      if (pathStyle) {
        segments.add(bucket);
      } else if (!_hostAlreadyContainsCloudBucket(host, bucket)) {
        host = '$bucket.$host';
      }
      if (key != null && key.isNotEmpty) {
        segments.addAll(key.split('/'));
      }
    } else if (key != null && key.isNotEmpty) {
      segments.addAll(key.split('/'));
    }

    final hostHeader = port != null ? '$host:$port' : host;
    final canonicalUri = s3EncodePath(segments);
    final entries = <MapEntry<String, String>>[
      if (queryParams != null) ...queryParams.entries,
    ];
    final canonicalQuery = s3CanonicalQueryString(entries);
    final rawUrl = canonicalQuery.isEmpty
        ? '$scheme://$hostHeader$canonicalUri'
        : '$scheme://$hostHeader$canonicalUri?$canonicalQuery';

    return S3RequestTarget(
      scheme: scheme,
      hostHeader: hostHeader,
      canonicalUri: canonicalUri,
      queryEntries: entries,
      canonicalQuery: canonicalQuery,
      uri: Uri.parse(rawUrl),
    );
  }

  HttpClient _createHttpClient() {
    final client = _httpClientFactory != null
        ? _httpClientFactory()
        : HttpClient();
    client.connectionTimeout = connectionTimeout;
    client.idleTimeout = const Duration(seconds: 15);
    // 禁用自动解压：既保证下载 .gz 等压缩对象字节完整，又避免 dart:io 注入 Accept-Encoding。
    client.autoUncompress = false;
    return client;
  }

  HttpClient _acquireSharedHttp() {
    if (_closed) {
      throw const S3ClientError('S3Client is already closed');
    }
    return _sharedHttp ??= _createHttpClient();
  }

  /// 释放底层连接池。
  void close({bool force = false}) {
    if (_closed) return;
    _closed = true;
    _sharedHttp?.close(force: force);
    _sharedHttp = null;
  }

  // ── S3 REST API 操作 ─────────────────────────────────────

  /// 列出账号下全部存储桶（`GET /`，服务级端点，绝不拼桶前缀）。
  Future<List<S3BucketInfo>> listBuckets() async {
    final resp = await _sendBuffered(method: 'GET');
    _ensureStatus(resp, const {200});
    final doc = _parseXml(resp.bodyText);
    final bucketsEl = doc.findAllElements('Buckets');
    if (bucketsEl.isEmpty) return const [];
    final out = <S3BucketInfo>[];
    for (final b in bucketsEl.first.findElements('Bucket')) {
      final name = _childText(b, 'Name')?.trim() ?? '';
      if (name.isEmpty) continue;
      final createdRaw = _childText(b, 'CreationDate')?.trim();
      out.add(
        S3BucketInfo(
          name: name,
          creationDate: createdRaw == null || createdRaw.isEmpty
              ? null
              : DateTime.tryParse(createdRaw),
          location: _childText(b, 'Location')?.trim(),
          extranetEndpoint: _childText(b, 'ExtranetEndpoint')?.trim(),
        ),
      );
    }
    return out;
  }

  /// 单页列举桶内对象（`GET /?list-type=2&...` 或路径风格 `GET /bucket?list-type=2&...`）。
  Future<S3ListPage> listObjectsV2Page(
    String bucket, {
    String prefix = '',
    String delimiter = '/',
    int maxKeys = 1000,
    String? continuationToken,
    String? startAfter,
  }) async {
    validateBucketName(bucket);
    final clampedMax = maxKeys.clamp(1, 1000);
    final query = <String, String>{
      'list-type': '2',
      if (prefix.isNotEmpty) 'prefix': prefix,
      if (delimiter.isNotEmpty) 'delimiter': delimiter,
      if (continuationToken != null && continuationToken.isNotEmpty)
        'continuation-token': continuationToken,
      if (startAfter != null && startAfter.isNotEmpty)
        'start-after': startAfter,
      'max-keys': '$clampedMax',
    };

    final resp = await _sendBuffered(
      method: 'GET',
      bucket: bucket,
      queryParams: query,
    );
    _ensureStatus(resp, const {200});
    final doc = _parseXml(resp.bodyText);
    final root = doc.rootElement;
    final urlEncoded =
        _childText(root, 'EncodingType')?.trim().toLowerCase() == 'url';

    String decodeIfNeeded(String raw) =>
        urlEncoded ? Uri.decodeQueryComponent(raw) : raw;

    final isTruncated =
        (_childText(root, 'IsTruncated')?.trim().toLowerCase() ?? 'false') ==
        'true';
    final nextToken = _childText(root, 'NextContinuationToken')?.trim();

    final objects = <S3ObjectSummary>[];
    for (final c in root.findElements('Contents')) {
      final rawKey = _childText(c, 'Key');
      if (rawKey == null || rawKey.isEmpty) continue;
      final modRaw = _childText(c, 'LastModified')?.trim();
      final etagRaw = _childText(c, 'ETag')?.trim();
      objects.add(
        S3ObjectSummary(
          key: decodeIfNeeded(rawKey),
          size: int.tryParse(_childText(c, 'Size')?.trim() ?? '') ?? 0,
          lastModified: modRaw == null || modRaw.isEmpty
              ? null
              : DateTime.tryParse(modRaw),
          etag: etagRaw == null ? null : _trimQuotes(etagRaw),
          storageClass: _childText(c, 'StorageClass')?.trim(),
        ),
      );
    }

    final prefixes = <String>[];
    for (final cp in root.findElements('CommonPrefixes')) {
      final rawPrefix = _childText(cp, 'Prefix');
      if (rawPrefix != null && rawPrefix.isNotEmpty) {
        prefixes.add(decodeIfNeeded(rawPrefix));
      }
    }

    return S3ListPage(
      objects: objects,
      commonPrefixes: prefixes,
      isTruncated: isTruncated,
      nextContinuationToken:
          (nextToken != null && nextToken.isNotEmpty) ? nextToken : null,
    );
  }

  /// 自动翻页列举指定前缀下的全部对象与公共目录前缀。
  Future<S3ListPage> listAllObjectsV2(
    String bucket, {
    String prefix = '',
    bool recursive = false,
  }) async {
    final delimiter = recursive ? '' : '/';
    final allObjects = <S3ObjectSummary>[];
    final allPrefixes = <String>[];
    String? token;

    while (true) {
      final page = await listObjectsV2Page(
        bucket,
        prefix: prefix,
        delimiter: delimiter,
        maxKeys: 1000,
        continuationToken: token,
      );
      allObjects.addAll(page.objects);
      allPrefixes.addAll(page.commonPrefixes);
      if (!page.isTruncated || page.nextContinuationToken == null) break;
      if (page.nextContinuationToken == token) break;
      token = page.nextContinuationToken;
    }

    return S3ListPage(objects: allObjects, commonPrefixes: allPrefixes);
  }

  /// 读取单个对象 HEAD 元数据（绝不附带额外 `GET ?acl` 调用）。
  Future<S3HeadResult> headObject(String bucket, String key) async {
    validateBucketName(bucket);
    validateObjectKey(key);

    final resp = await _sendBuffered(
      method: 'HEAD',
      bucket: bucket,
      key: key,
    );
    _ensureStatus(resp, const {200});

    final size = int.tryParse(resp.headers['content-length'] ?? '') ?? 0;
    final etagRaw = resp.headers['etag'];
    final etag = etagRaw != null ? _trimQuotes(etagRaw) : null;
    final contentType = resp.headers['content-type'];
    final storageClass =
        resp.headers['x-amz-storage-class'] ??
        resp.headers['x-oss-storage-class'] ??
        resp.headers['x-cos-storage-class'];

    DateTime? lastModified;
    final rawMod = resp.headers['last-modified'];
    if (rawMod != null && rawMod.isNotEmpty) {
      lastModified = _parseHttpDate(rawMod);
    }

    final meta = <String, String>{};
    for (final entry in resp.headers.entries) {
      final k = entry.key.toLowerCase();
      final v = entry.value;
      if (v.isEmpty) continue;
      if (k.startsWith('x-amz-meta-')) {
        meta[k.substring('x-amz-meta-'.length)] = v;
      } else if (k.startsWith('x-oss-meta-')) {
        meta[k.substring('x-oss-meta-'.length)] = v;
      } else if (k.startsWith('x-cos-meta-')) {
        meta[k.substring('x-cos-meta-'.length)] = v;
      } else if (_preservedHeadHeaders.contains(k)) {
        meta[k] = v;
      }
    }

    return S3HeadResult(
      size: size,
      lastModified: lastModified,
      etag: etag,
      contentType: contentType,
      storageClass: storageClass,
      metadata: meta,
    );
  }

  /// 流式下载对象（支持 [cancelToken] 立即中断底层连接）。
  Future<S3DownloadStream> getObject(
    String bucket,
    String key, {
    S3CancelToken? cancelToken,
  }) async {
    validateBucketName(bucket);
    validateObjectKey(key);
    if (cancelToken?.isCancelled ?? false) {
      throw const S3CancelledException();
    }

    final dedicatedClient = _createHttpClient();
    var clientClosed = false;
    void closeDedicated() {
      if (clientClosed) return;
      clientClosed = true;
      dedicatedClient.close(force: true);
    }

    void onCancel() => closeDedicated();
    cancelToken?._addListener(onCancel);

    try {
      final target = buildRequestTarget(bucket: bucket, key: key);
      final req = await dedicatedClient.openUrl('GET', target.uri);
      req.followRedirects = false;
      _applySignedHeaders(
        req,
        method: 'GET',
        target: target,
        signableHeaders: {'host': target.hostHeader},
        payloadHash: s3EmptyPayloadSha256,
      );

      final resp = await req.close();
      if (resp.statusCode != 200) {
        final bodyBytes = await _readStreamBytes(resp);
        cancelToken?._removeListener(onCancel);
        closeDedicated();
        throw _buildHttpException(
          resp.statusCode,
          resp.reasonPhrase,
          _flattenHeaders(resp.headers),
          bodyBytes,
        );
      }

      final headers = _flattenHeaders(resp.headers);
      final contentLength = resp.contentLength >= 0
          ? resp.contentLength
          : int.tryParse(headers['content-length'] ?? '');
      final etagRaw = headers['etag'];

      late final StreamController<List<int>> controller;
      StreamSubscription<List<int>>? sub;

      void cleanup() {
        cancelToken?._removeListener(onCancel);
        closeDedicated();
      }

      controller = StreamController<List<int>>(
        onListen: () {
          sub = resp.listen(
            controller.add,
            onError: (Object err, StackTrace st) {
              if (!controller.isClosed) {
                controller.addError(
                  (cancelToken?.isCancelled ?? false)
                      ? const S3CancelledException()
                      : err,
                  st,
                );
                controller.close();
              }
              cleanup();
            },
            onDone: () {
              if (!controller.isClosed) controller.close();
              cleanup();
            },
            cancelOnError: true,
          );
        },
        onPause: () => sub?.pause(),
        onResume: () => sub?.resume(),
        onCancel: () async {
          await sub?.cancel();
          cleanup();
        },
      );

      return S3DownloadStream(
        stream: controller.stream,
        contentLength: contentLength,
        etag: etagRaw != null ? _trimQuotes(etagRaw) : null,
        contentType: headers['content-type'],
        onClose: () {
          sub?.cancel();
          if (!controller.isClosed) controller.close();
          cleanup();
        },
      );
    } catch (e) {
      cancelToken?._removeListener(onCancel);
      closeDedicated();
      if (cancelToken?.isCancelled ?? false) {
        throw const S3CancelledException();
      }
      rethrow;
    }
  }

  /// 单次上传完整对象（支持 0 字节目录占位、实时进度回调与 [cancelToken] 取消）。
  Future<String> putObject(
    String bucket,
    String key,
    Uint8List data, {
    String? contentType,
    Map<String, String>? metadata,
    void Function(int sentBytes)? onProgress,
    S3CancelToken? cancelToken,
  }) async {
    validateBucketName(bucket);
    validateObjectKey(key);

    final extraHeaders = <String, String>{};
    if (metadata != null) {
      for (final entry in metadata.entries) {
        final lower = entry.key.trim().toLowerCase();
        if (lower.isEmpty || lower == 'content-type') continue;
        if (lower.startsWith('x-amz-')) {
          extraHeaders[lower] = entry.value;
        } else {
          extraHeaders['x-amz-meta-$lower'] = entry.value;
        }
      }
    }

    final resolvedContentType =
        contentType ??
        metadata?.entries
            .where((e) => e.key.toLowerCase() == 'content-type')
            .map((e) => e.value)
            .firstOrNull;

    final resp = await _sendBuffered(
      method: 'PUT',
      bucket: bucket,
      key: key,
      extraSignableHeaders: extraHeaders,
      contentType: resolvedContentType,
      body: data,
      onProgress: onProgress,
      cancelToken: cancelToken,
    );
    _ensureStatus(resp, const {200, 201});
    final etag = resp.headers['etag'];
    return etag != null ? _trimQuotes(etag) : '';
  }

  /// 服务端对象复制（`PUT` + `x-amz-copy-source`）。
  Future<String> copyObject(
    String bucket,
    String destKey,
    String srcBucket,
    String srcKey,
  ) async {
    validateBucketName(bucket);
    validateObjectKey(destKey);
    validateBucketName(srcBucket);
    validateObjectKey(srcKey);

    final copySource = s3EncodeCopySource(srcBucket, srcKey);
    final resp = await _sendBuffered(
      method: 'PUT',
      bucket: bucket,
      key: destKey,
      extraSignableHeaders: {'x-amz-copy-source': copySource},
      body: Uint8List(0),
    );
    _ensureStatus(resp, const {200});

    if (resp.bodyBytes.isNotEmpty) {
      final doc = _parseXml(resp.bodyText);
      _throwIfEmbeddedXmlError(doc, resp);
      final etag = doc.findAllElements('ETag').firstOrNull?.innerText.trim();
      if (etag != null && etag.isNotEmpty) return _trimQuotes(etag);
    }
    final headerEtag = resp.headers['etag'];
    return headerEtag != null ? _trimQuotes(headerEtag) : '';
  }

  /// 删除单个对象（兼容返回 204 与 200 的服务商）。
  Future<void> deleteObject(String bucket, String key) async {
    validateBucketName(bucket);
    validateObjectKey(key);

    final resp = await _sendBuffered(
      method: 'DELETE',
      bucket: bucket,
      key: key,
    );
    _ensureStatus(resp, const {200, 204});
  }

  /// 初始化分片上传（`POST ?uploads=`），返回 `UploadId`。
  Future<String> createMultipartUpload(
    String bucket,
    String key, {
    String? contentType,
    Map<String, String>? metadata,
  }) async {
    validateBucketName(bucket);
    validateObjectKey(key);

    final extraHeaders = <String, String>{};
    if (metadata != null) {
      for (final entry in metadata.entries) {
        final lower = entry.key.trim().toLowerCase();
        if (lower.isEmpty || lower == 'content-type') continue;
        if (lower.startsWith('x-amz-')) {
          extraHeaders[lower] = entry.value;
        } else {
          extraHeaders['x-amz-meta-$lower'] = entry.value;
        }
      }
    }

    final resp = await _sendBuffered(
      method: 'POST',
      bucket: bucket,
      key: key,
      queryParams: const {'uploads': ''},
      extraSignableHeaders: extraHeaders,
      contentType: contentType,
      body: Uint8List(0),
    );
    _ensureStatus(resp, const {200});

    final doc = _parseXml(resp.bodyText);
    _throwIfEmbeddedXmlError(doc, resp);
    final uploadId = doc
        .findAllElements('UploadId')
        .firstOrNull
        ?.innerText
        .trim();
    if (uploadId == null || uploadId.isEmpty) {
      throw const FormatException('Missing <UploadId> in InitiateMultipartUpload response');
    }
    return uploadId;
  }

  /// 上传单个分片（`PUT ?partNumber=N&uploadId=ID`），返回去除引号的 ETag。
  Future<String> uploadPart(
    String bucket,
    String key,
    String uploadId,
    int partNumber,
    Uint8List chunk, {
    void Function(int sentBytes)? onProgress,
    S3CancelToken? cancelToken,
  }) async {
    validateBucketName(bucket);
    validateObjectKey(key);
    if (partNumber < 1 || partNumber > 10000) {
      throw S3ValidationError('Invalid partNumber: $partNumber', field: 'partNumber');
    }

    final resp = await _sendBuffered(
      method: 'PUT',
      bucket: bucket,
      key: key,
      queryParams: {'partNumber': '$partNumber', 'uploadId': uploadId},
      body: chunk,
      onProgress: onProgress,
      cancelToken: cancelToken,
    );
    _ensureStatus(resp, const {200});
    final etag = resp.headers['etag'];
    return etag != null ? _trimQuotes(etag) : '';
  }

  /// 合并已上传分片（`POST ?uploadId=ID`），返回最终对象 ETag。
  Future<String> completeMultipartUpload(
    String bucket,
    String key,
    String uploadId,
    List<S3CompletedPart> parts,
  ) async {
    validateBucketName(bucket);
    validateObjectKey(key);

    final sorted = List<S3CompletedPart>.of(parts)
      ..sort((a, b) => a.partNumber.compareTo(b.partNumber));

    final builder = XmlBuilder();
    builder.element('CompleteMultipartUpload', nest: () {
      for (final p in sorted) {
        builder.element('Part', nest: () {
          builder.element('PartNumber', nest: '${p.partNumber}');
          builder.element('ETag', nest: '"${_trimQuotes(p.etag)}"');
        });
      }
    });
    final xmlBytes = Uint8List.fromList(
      utf8.encode(builder.buildDocument().toXmlString()),
    );

    final resp = await _sendBuffered(
      method: 'POST',
      bucket: bucket,
      key: key,
      queryParams: {'uploadId': uploadId},
      contentType: 'application/xml',
      body: xmlBytes,
    );
    _ensureStatus(resp, const {200});

    if (resp.bodyBytes.isNotEmpty) {
      final doc = _parseXml(resp.bodyText);
      _throwIfEmbeddedXmlError(doc, resp);
      final etag = doc.findAllElements('ETag').firstOrNull?.innerText.trim();
      if (etag != null && etag.isNotEmpty) return _trimQuotes(etag);
    }
    final headerEtag = resp.headers['etag'];
    return headerEtag != null ? _trimQuotes(headerEtag) : '';
  }

  /// 中止未完成的分片上传（`DELETE ?uploadId=ID`）。
  Future<void> abortMultipartUpload(
    String bucket,
    String key,
    String uploadId,
  ) async {
    validateBucketName(bucket);
    validateObjectKey(key);

    final resp = await _sendBuffered(
      method: 'DELETE',
      bucket: bucket,
      key: key,
      queryParams: {'uploadId': uploadId},
    );
    _ensureStatus(resp, const {200, 204});
  }

  /// 生成 SigV4 预签名 GET 外链（有效期 1 秒至 7 天）。
  String presignGetUrl(
    String bucket,
    String key, {
    int expiresSeconds = 3600,
    DateTime? timestamp,
  }) {
    validateBucketName(bucket);
    validateObjectKey(key);
    if (isAnonymous) {
      throw const S3AnonymousError(
        'Presigned URL cannot be generated for anonymous requests',
      );
    }
    if (expiresSeconds < 1 || expiresSeconds > 604800) {
      throw S3ValidationError(
        'Presigned URL expiry must be between 1 and 604800 seconds',
        field: 'expires',
      );
    }

    final target = buildRequestTarget(bucket: bucket, key: key);
    return presignS3Url(
      method: 'GET',
      scheme: target.scheme,
      hostHeader: target.hostHeader,
      canonicalUri: target.canonicalUri,
      accessKey: accessKey,
      secretKey: secretKey,
      region: region,
      sessionToken: sessionToken,
      timestamp: timestamp ?? DateTime.now().toUtc(),
      expiresSeconds: expiresSeconds,
    );
  }

  // ── 底层 HTTP 收发 ───────────────────────────────────────

  Future<_BufferedResponse> _sendBuffered({
    required String method,
    String? bucket,
    String? key,
    Map<String, String>? queryParams,
    Map<String, String>? extraSignableHeaders,
    String? contentType,
    Uint8List? body,
    void Function(int sentBytes)? onProgress,
    S3CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      throw const S3CancelledException();
    }

    final useDedicated = cancelToken != null;
    final client = useDedicated ? _createHttpClient() : _acquireSharedHttp();
    void onCancel() {
      if (useDedicated) client.close(force: true);
    }

    cancelToken?._addListener(onCancel);

    try {
      final target = buildRequestTarget(
        bucket: bucket,
        key: key,
        queryParams: queryParams,
      );
      final req = await client.openUrl(method, target.uri);
      req.followRedirects = false;

      final signable = <String, String>{
        'host': target.hostHeader,
        ...?extraSignableHeaders,
      };
      final payloadBytes = body ?? Uint8List(0);
      final payloadHash = s3Sha256Hex(payloadBytes);

      _applySignedHeaders(
        req,
        method: method,
        target: target,
        signableHeaders: signable,
        payloadHash: payloadHash,
        contentType: contentType,
      );

      final upperMethod = method.toUpperCase();
      if (body != null || upperMethod == 'PUT' || upperMethod == 'POST') {
        req.contentLength = payloadBytes.length;
      }

      if (payloadBytes.isNotEmpty) {
        const chunkSize = 64 * 1024;
        const flushEvery = 512 * 1024;
        var offset = 0;
        var sinceFlush = 0;
        while (offset < payloadBytes.length) {
          if (cancelToken?.isCancelled ?? false) {
            req.abort();
            throw const S3CancelledException();
          }
          final end = (offset + chunkSize < payloadBytes.length)
              ? offset + chunkSize
              : payloadBytes.length;
          req.add(Uint8List.sublistView(payloadBytes, offset, end));
          sinceFlush += end - offset;
          offset = end;
          onProgress?.call(offset);
          if (sinceFlush >= flushEvery && offset < payloadBytes.length) {
            await req.flush();
            sinceFlush = 0;
          }
        }
      } else if (onProgress != null && body != null) {
        onProgress(0);
      }

      final resp = await req.close();
      final respBytes = await _readStreamBytes(resp);
      return _BufferedResponse(
        statusCode: resp.statusCode,
        reasonPhrase: resp.reasonPhrase,
        headers: _flattenHeaders(resp.headers),
        bodyBytes: respBytes,
      );
    } catch (e) {
      if (cancelToken?.isCancelled ?? false) {
        throw const S3CancelledException();
      }
      rethrow;
    } finally {
      cancelToken?._removeListener(onCancel);
      if (useDedicated) {
        client.close(force: true);
      }
    }
  }

  void _applySignedHeaders(
    HttpClientRequest req, {
    required String method,
    required S3RequestTarget target,
    required Map<String, String> signableHeaders,
    required String payloadHash,
    String? contentType,
  }) {
    req.headers.set(HttpHeaders.hostHeader, target.hostHeader);
    req.headers.set(HttpHeaders.userAgentHeader, userAgent);
    if (contentType != null && contentType.isNotEmpty) {
      req.headers.set(HttpHeaders.contentTypeHeader, contentType);
    }
    for (final entry in signableHeaders.entries) {
      final lower = entry.key.toLowerCase();
      if (lower == 'host') continue;
      req.headers.set(lower, entry.value);
    }

    if (!isAnonymous) {
      final signed = signS3Request(
        method: method,
        canonicalUri: target.canonicalUri,
        queryParams: target.queryEntries,
        headers: signableHeaders,
        payloadHash: payloadHash,
        accessKey: accessKey,
        secretKey: secretKey,
        region: region,
        sessionToken: sessionToken,
        timestamp: DateTime.now().toUtc(),
      );
      for (final entry in signed.authHeaders.entries) {
        req.headers.set(entry.key, entry.value);
      }
    }
  }

  // ── 响应校验与 XML/日期解析 ──────────────────────────────

  void _ensureStatus(_BufferedResponse resp, Set<int> expected) {
    if (expected.contains(resp.statusCode)) return;
    throw _buildHttpException(
      resp.statusCode,
      resp.reasonPhrase,
      resp.headers,
      resp.bodyBytes,
    );
  }

  void _throwIfEmbeddedXmlError(XmlDocument doc, _BufferedResponse resp) {
    final errEl = doc.findAllElements('Error').firstOrNull;
    if (errEl == null) return;
    final code = _childText(errEl, 'Code')?.trim();
    final msg = _childText(errEl, 'Message')?.trim();
    final endpoint = _childText(errEl, 'Endpoint')?.trim();
    final reqId = _childText(errEl, 'RequestId')?.trim();
    throw S3HttpException(
      statusCode: resp.statusCode,
      code: code,
      message: msg ?? code ?? 'S3 error',
      endpoint: endpoint,
      requestId: reqId,
      rawBody: resp.bodyText,
    );
  }

  S3HttpException _buildHttpException(
    int statusCode,
    String reasonPhrase,
    Map<String, String> headers,
    Uint8List bodyBytes,
  ) {
    final text = utf8.decode(bodyBytes, allowMalformed: true).trim();
    String? code;
    String? message;
    String? endpoint;
    String? requestId =
        headers['x-amz-request-id'] ?? headers['x-oss-request-id'];

    if (text.startsWith('<')) {
      try {
        final doc = XmlDocument.parse(text);
        final errEl = doc.rootElement.name.local == 'Error'
            ? doc.rootElement
            : doc.findAllElements('Error').firstOrNull;
        if (errEl != null) {
          code = _childText(errEl, 'Code')?.trim();
          message = _childText(errEl, 'Message')?.trim();
          endpoint = _childText(errEl, 'Endpoint')?.trim();
          requestId ??= _childText(errEl, 'RequestId')?.trim();
        }
      } catch (_) {}
    }

    if (statusCode >= 300 && statusCode < 400) {
      endpoint ??= headers['location'];
      final bucketRegion = headers['x-amz-bucket-region'];
      if (message == null || message.isEmpty) {
        if (endpoint != null && endpoint.isNotEmpty) {
          message = 'Redirected to $endpoint';
        } else if (bucketRegion != null && bucketRegion.isNotEmpty) {
          message = 'Bucket belongs to region $bucketRegion';
        }
      }
      code ??= 'Redirect';
    }

    message ??= text.isNotEmpty && !text.startsWith('<') ? text : reasonPhrase;

    return S3HttpException(
      statusCode: statusCode,
      code: code,
      message: message,
      endpoint: endpoint,
      requestId: requestId,
      rawBody: text.isEmpty ? null : text,
    );
  }

  static XmlDocument _parseXml(String text) {
    try {
      return XmlDocument.parse(text);
    } on XmlException catch (e) {
      throw FormatException('Invalid XML response: ${e.message}');
    }
  }

  static String? _childText(XmlElement parent, String localName) {
    for (final child in parent.childElements) {
      if (child.name.local == localName) {
        return child.innerText;
      }
    }
    return null;
  }

  static Future<Uint8List> _readStreamBytes(Stream<List<int>> stream) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  static Map<String, String> _flattenHeaders(HttpHeaders headers) {
    final out = <String, String>{};
    headers.forEach((name, values) {
      if (values.isNotEmpty) {
        out[name.toLowerCase()] = values.join(', ');
      }
    });
    return out;
  }

  static String _trimQuotes(String raw) {
    var s = raw.trim();
    if (s.startsWith('"')) s = s.substring(1);
    if (s.endsWith('"')) s = s.substring(0, s.length - 1);
    return s;
  }

  static DateTime? _parseHttpDate(String raw) {
    try {
      return HttpDate.parse(raw);
    } catch (_) {
      return DateTime.tryParse(raw);
    }
  }

  static const Set<String> _preservedHeadHeaders = {
    'cache-control',
    'content-disposition',
    'content-encoding',
    'content-language',
    'x-amz-website-redirect-location',
  };
}

class _BufferedResponse {
  const _BufferedResponse({
    required this.statusCode,
    required this.reasonPhrase,
    required this.headers,
    required this.bodyBytes,
  });

  final int statusCode;
  final String reasonPhrase;
  final Map<String, String> headers;
  final Uint8List bodyBytes;

  String get bodyText => utf8.decode(bodyBytes, allowMalformed: true);
}
