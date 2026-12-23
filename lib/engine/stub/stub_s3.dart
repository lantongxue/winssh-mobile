/// 离线占位 S3 引擎（仅测试 / 离线预览使用，不触网）。
///
/// 内置若干存储桶与示例对象，完整模拟根模式列桶、固定桶浏览、新建目录、
/// 文件/目录重命名、删除、对象 HEAD 详情、SigV4 预签名链接与字节读写。
library;

import 'dart:convert';
import 'dart:typed_data';

import '../../domain/s3.dart';
import '../api.dart';
import '../s3/dart_s3_api.dart';

class StubS3Object {
  StubS3Object({
    required this.bytes,
    required this.modified,
    this.contentType = 'application/octet-stream',
    this.etag = '9a4f8c2e1b0d7f3a81e2c4b9',
    this.storageClass = 'STANDARD',
  });

  Uint8List bytes;
  DateTime modified;
  String contentType;
  String etag;
  String storageClass;
}

class StubS3Bucket {
  StubS3Bucket({required this.name, required this.createdAt});

  final String name;
  final DateTime createdAt;
  final Map<String, StubS3Object> objects = {};
}

class StubS3Api implements S3Api {
  StubS3Api({Map<String, StubS3Bucket>? initialBuckets}) {
    if (initialBuckets != null) {
      _buckets.addAll(initialBuckets);
    } else {
      _seedDefaults();
    }
  }

  final Map<String, StubS3Bucket> _buckets = {};

  void _seedDefaults() {
    final now = DateTime(2026, 12, 23, 21, 40, 18);
    final assets = StubS3Bucket(
      name: 'prod-assets',
      createdAt: DateTime(2025, 8, 14),
    );
    assets.objects['releases/v2.4/manifest.json'] = StubS3Object(
      bytes: Uint8List.fromList(utf8.encode('{"version":"2.4.0"}')),
      modified: now,
      contentType: 'application/json',
      etag: 'a1b2c3d4e5f6',
    );
    assets.objects['releases/v2.4/app.apk'] = StubS3Object(
      bytes: Uint8List(4096),
      modified: now.subtract(const Duration(minutes: 12)),
      contentType: 'application/vnd.android.package-archive',
      etag: '9a4f8c2e1b0d',
    );
    assets.objects['README.md'] = StubS3Object(
      bytes: Uint8List.fromList(utf8.encode('# prod-assets\n')),
      modified: now.subtract(const Duration(hours: 2)),
      contentType: 'text/markdown',
      etag: '112233445566',
    );

    final backups = StubS3Bucket(
      name: 'winssh-backups',
      createdAt: DateTime(2025, 11, 2),
    );
    backups.objects['daily/winssh_backup_20261223_080000.wspbak'] = StubS3Object(
      bytes: Uint8List(1024),
      modified: now.subtract(const Duration(hours: 13)),
      contentType: 'application/octet-stream',
      etag: 'ff00ee11dd22',
    );

    _buckets[assets.name] = assets;
    _buckets[backups.name] = backups;
  }

  StubS3Bucket _bucketOrCreate(String name, {bool createIfMissing = false}) {
    final existing = _buckets[name];
    if (existing != null) return existing;
    if (!createIfMissing) {
      throw EngineException('HTTP 404 NoSuchBucket: $name');
    }
    final created = StubS3Bucket(name: name, createdAt: DateTime.now());
    _buckets[name] = created;
    return created;
  }

  Uint8List readBytes(HostRow host, String panelPath) {
    final loc = DartS3Api.locateObject(host, panelPath);
    final bucket = _bucketOrCreate(loc.bucket);
    final obj = bucket.objects[loc.key];
    if (obj == null) throw EngineException('HTTP 404 NoSuchKey: ${loc.key}');
    return obj.bytes;
  }

  void writeBytes(
    HostRow host,
    String panelPath,
    Uint8List bytes, {
    String contentType = 'application/octet-stream',
  }) {
    final loc = DartS3Api.locateObject(host, panelPath);
    final bucket = _bucketOrCreate(loc.bucket, createIfMissing: true);
    bucket.objects[loc.key] = StubS3Object(
      bytes: bytes,
      modified: DateTime.now(),
      contentType: contentType,
      etag: 'stub-${bytes.length}',
    );
  }

  @override
  Future<S3TestResult> testConnection(HostRow host) async {
    if (host.hostname.trim().isEmpty) {
      throw const EngineException('请填写 S3 Endpoint 地址');
    }
    final fixed = host.s3Settings.bucket.trim();
    if (fixed.isEmpty) {
      return S3TestResult(latencyMs: 18, bucketCount: _buckets.length);
    }
    return S3TestResult(latencyMs: 14, bucket: fixed);
  }

  @override
  Future<List<S3Entry>> list(HostRow host, String panelPath) async {
    if (DartS3Api.isRootList(host, panelPath)) {
      return _buckets.values
          .map(
            (b) => S3Entry(
              name: b.name,
              path: '/${b.name}',
              bucket: b.name,
              key: '',
              kind: S3EntryKind.bucket,
              modified: b.createdAt,
            ),
          )
          .toList(growable: false);
    }

    final loc = DartS3Api.locate(host, panelPath);
    final bucket = _bucketOrCreate(loc.bucket, createIfMissing: true);
    final prefix = loc.key.isEmpty ? '' : '${loc.key}/';
    final panelPrefix = DartS3Api.isRootMode(host) ? '/${loc.bucket}' : '';

    final entries = <S3Entry>[];
    final seenDirs = <String>{};

    for (final entry in bucket.objects.entries) {
      final key = entry.key;
      if (!key.startsWith(prefix) || key == prefix) continue;
      final rel = key.substring(prefix.length);
      final slash = rel.indexOf('/');
      if (slash >= 0) {
        final dirName = rel.substring(0, slash);
        if (dirName.isEmpty || !seenDirs.add(dirName)) continue;
        final dirKey = '$prefix$dirName/';
        entries.add(
          S3Entry(
            name: dirName,
            path: '$panelPrefix/$prefix$dirName',
            bucket: loc.bucket,
            key: dirKey,
            kind: S3EntryKind.dir,
          ),
        );
      } else {
        entries.add(
          S3Entry(
            name: rel,
            path: '$panelPrefix/$key',
            bucket: loc.bucket,
            key: key,
            kind: S3EntryKind.file,
            size: entry.value.bytes.length,
            modified: entry.value.modified,
            etag: entry.value.etag,
            contentType: entry.value.contentType,
            storageClass: entry.value.storageClass,
          ),
        );
      }
    }

    return entries;
  }

  @override
  Future<S3ObjectDetail> stat(HostRow host, String panelPath) async {
    final loc = DartS3Api.locateObject(host, panelPath);
    final bucket = _bucketOrCreate(loc.bucket);
    final obj = bucket.objects[loc.key];
    if (obj == null) throw EngineException('HTTP 404 NoSuchKey: ${loc.key}');
    return S3ObjectDetail(
      bucket: loc.bucket,
      key: loc.key,
      size: obj.bytes.length,
      modified: obj.modified,
      etag: obj.etag,
      contentType: obj.contentType,
      storageClass: obj.storageClass,
    );
  }

  @override
  Future<void> createDir(HostRow host, String panelPath) async {
    final loc = DartS3Api.locateObject(host, panelPath);
    final bucket = _bucketOrCreate(loc.bucket, createIfMissing: true);
    bucket.objects['${loc.key}/'] = StubS3Object(
      bytes: Uint8List(0),
      modified: DateTime.now(),
    );
  }

  @override
  Future<void> rename(
    HostRow host,
    String fromPanelPath,
    String toPanelPath,
  ) async {
    final from = DartS3Api.locateObject(host, fromPanelPath);
    final to = DartS3Api.locateObject(host, toPanelPath);
    if (from.bucket != to.bucket) {
      throw const EngineException('不支持跨存储桶重命名');
    }
    final bucket = _bucketOrCreate(from.bucket);
    if (bucket.objects.containsKey(to.key) ||
        bucket.objects.keys.any((k) => k.startsWith('${to.key}/'))) {
      throw const EngineException('目标名称已存在');
    }
    final direct = bucket.objects.remove(from.key);
    if (direct != null) {
      bucket.objects[to.key] = direct;
      return;
    }
    final fromPrefix = '${from.key}/';
    final toPrefix = '${to.key}/';
    if (to.key.startsWith(fromPrefix)) {
      throw const EngineException('不能将目录移动到自身内部');
    }
    final matching = bucket.objects.keys
        .where((k) => k.startsWith(fromPrefix))
        .toList();
    if (matching.isEmpty) {
      throw const EngineException('源对象不存在');
    }
    for (final key in matching) {
      final value = bucket.objects.remove(key)!;
      bucket.objects['$toPrefix${key.substring(fromPrefix.length)}'] = value;
    }
  }

  @override
  Future<void> remove(HostRow host, S3Entry entry) async {
    if (entry.isBucket) throw const EngineException('不支持删除存储桶');
    final loc = DartS3Api.locateObject(host, entry.path);
    final bucket = _bucketOrCreate(loc.bucket);
    if (entry.isFile) {
      bucket.objects.remove(loc.key);
      return;
    }
    final prefix = '${loc.key}/';
    bucket.objects.removeWhere((k, _) => k.startsWith(prefix));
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
    final loc = DartS3Api.locateObject(host, panelPath);
    final parsed = parseS3Endpoint(
      host.hostname,
      region: host.s3Settings.region,
    );
    final region = resolveS3Region(host.s3Settings.region, parsed.normalizedUrl);
    final pathStyle = s3UsesPathStyle(host.s3Settings.addressing);
    final base = pathStyle
        ? '${parsed.normalizedUrl}/${loc.bucket}/${loc.key}'
        : '${parsed.scheme}://${loc.bucket}.${parsed.displayHost}/${loc.key}';
    final secs = expires.inSeconds.clamp(1, 604800);
    return '$base?X-Amz-Algorithm=AWS4-HMAC-SHA256'
        '&X-Amz-Credential=${Uri.encodeQueryComponent('${host.user}/20261223/$region/s3/aws4_request')}'
        '&X-Amz-Date=20261223T120000Z'
        '&X-Amz-Expires=$secs'
        '&X-Amz-SignedHeaders=host'
        '&X-Amz-Signature=stubsignature';
  }
}
