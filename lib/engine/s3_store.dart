/// S3 兼容协议客户端：基于 `minio` Dart SDK（design §6.5 P1）。
///
/// 与桌面端 `rust-s3` + `winssh-s3` 同语义，但不复用 Rust 代码：
/// - 签名、分片上传、XML 解析全部由 `minio` 包处理。
/// - 支持路径风格 / 虚拟主机风格（由 `pathStyle` 控制）。
/// - 四个动作：list / write / read / delete。
/// - 副本一律平铺在 root 下。
///
/// S3 服务商预设与桌面端 `winssh-s3::presets` 对齐。
library;

import 'dart:typed_data';

import 'package:minio/minio.dart';
import 'package:minio/models.dart';

/// S3 兼容协议远端存储客户端。
class S3Store {
  S3Store({
    required String endpoint,
    required this.region,
    required this.bucket,
    required this.root,
    required this.accessKeyId,
    required this.secretAccessKey,
    required this.pathStyle,
  }) : _minio = _createMinio(
         endpoint: endpoint,
         region: region,
         accessKey: accessKeyId,
         secretKey: secretAccessKey,
         pathStyle: pathStyle,
       );

  /// 存储区域（如 `us-east-1`）。
  final String region;

  /// 存储桶名称。
  final String bucket;

  /// 存储根目录 / 前缀路径（不带首尾 `/`）。
  final String root;

  /// 访问密钥 Access Key ID。
  final String accessKeyId;

  /// 访问私钥 Secret Access Key。
  final String secretAccessKey;

  /// 是否使用路径寻址模式（true = Path-Style）。
  final bool pathStyle;

  final Minio _minio;

  /// 用 endpoint / region / accessKey / secretKey / pathStyle 构造 Minio 客户端。
  ///
  /// `endpoint` 形如 `https://s3.amazonaws.com`，需拆出 scheme → `useSSL`，
  /// 去掉 scheme 后的 host:port → `endPoint`。
  static Minio _createMinio({
    required String endpoint,
    required String region,
    required String accessKey,
    required String secretKey,
    required bool pathStyle,
  }) {
    final uri = Uri.parse(endpoint);
    // endPoint 只需要 host[:port]，不含 scheme。
    final host = uri.hasPort
        ? '${uri.host}:${uri.port}'
        : uri.host;
    return Minio(
      endPoint: host,
      accessKey: accessKey,
      secretKey: secretKey,
      useSSL: uri.scheme == 'https',
      region: region,
      pathStyle: pathStyle,
    );
  }

  /// root 前缀（带尾 `/`，空 root 返回空串）。
  String get _rootPrefix {
    final r = root;
    if (r.isEmpty) return '';
    // 去掉首尾 `/` 后加尾 `/`
    var trimmed = r;
    while (trimmed.startsWith('/')) trimmed = trimmed.substring(1);
    while (trimmed.endsWith('/')) trimmed = trimmed.substring(0, trimmed.length - 1);
    return '$trimmed/';
  }

  /// 完整对象 key：`{root}/{name}`。
  String _objectKey(String name) => '${_rootPrefix}$name';

  /// 列出 root 下直接的那一层文件：`(文件名, 大小)`。
  Future<List<S3Object>> list() async {
    final prefix = _rootPrefix;
    final result = await _minio.listAllObjectsV2(
      bucket,
      prefix: prefix,
      recursive: false,
    );

    final objects = <S3Object>[];
    for (final obj in result.objects) {
      final key = obj.key;
      if (key == null) continue;

      // 跳过目录占位符（key 以 `/` 结尾或等于 prefix 本身）
      if (key.endsWith('/')) continue;
      if (key == prefix) continue;

      // 去掉 prefix 得到文件名
      final name = key.startsWith(prefix)
          ? key.substring(prefix.length)
          : key;
      if (name.isEmpty) continue;

      objects.add(S3Object(
        name: name,
        size: obj.size ?? 0,
        updatedAt: obj.lastModified?.toUtc().toIso8601String(),
      ));
    }

    return objects;
  }

  /// 写一个副本（同名覆盖）。
  Future<void> write(String name, Uint8List payload) async {
    final objectKey = _objectKey(name);
    // putObject 需要 Stream<Uint8List>
    final stream = Stream.value(payload);
    try {
      await _minio.putObject(
        bucket,
        objectKey,
        stream,
        size: payload.length,
      );
    } on MinioS3Error catch (e) {
      throw S3Exception(
        '上传 S3 备份失败: ${e.message ?? e.toString()}',
        _statusCodeFromError(e),
      );
    } on Exception catch (e) {
      throw S3Exception('上传 S3 备份失败: $e', 0);
    }
  }

  /// 读回一个副本的全部字节。
  Future<Uint8List> read(String name) async {
    final objectKey = _objectKey(name);
    try {
      final byteStream = await _minio.getObject(bucket, objectKey);
      // MinioByteStream 是 Stream<List<int>>，collect 成 Uint8List
      final builder = BytesBuilder();
      await for (final chunk in byteStream) {
        builder.add(chunk);
      }
      return builder.takeBytes();
    } on MinioS3Error catch (e) {
      throw S3Exception(
        '下载 S3 备份失败: ${e.message ?? e.toString()}',
        _statusCodeFromError(e),
      );
    } on Exception catch (e) {
      throw S3Exception('下载 S3 备份失败: $e', 0);
    }
  }

  /// 删一个副本。
  Future<void> delete(String name) async {
    final objectKey = _objectKey(name);
    try {
      await _minio.removeObject(bucket, objectKey);
    } on MinioS3Error catch (e) {
      final code = _statusCodeFromError(e);
      // 404 = 对象不存在，视为删除成功（与原实现一致）
      if (code == 404) return;
      throw S3Exception(
        '删除 S3 备份失败: ${e.message ?? e.toString()}',
        code,
      );
    } on Exception catch (e) {
      // 某些 S3 兼容服务对不存在的对象返回普通异常而非 MinioS3Error
      final msg = e.toString();
      if (msg.contains('404') || msg.contains('NoSuchKey')) return;
      throw S3Exception('删除 S3 备份失败: $e', 0);
    }
  }

  /// 关闭底层客户端（minio 包无显式 close，空实现）。
  void close() {}

  /// 从 MinioS3Error 中提取 HTTP 状态码。
  static int _statusCodeFromError(MinioS3Error e) {
    // MinioS3Error.response 是 MinioResponse?，其 statusCode 为 int
    return e.response?.statusCode ?? 0;
  }
}

/// S3 对象元数据。
class S3Object {
  const S3Object({
    required this.name,
    required this.size,
    this.updatedAt,
  });

  final String name;
  final int size;
  final String? updatedAt;
}

/// S3 操作异常。
class S3Exception implements Exception {
  const S3Exception(this.message, this.statusCode);

  final String message;
  final int statusCode;

  @override
  String toString() => message;
}

/// S3 服务商预设（与桌面端 `winssh-s3::presets` 对齐）。
class S3Preset {
  const S3Preset({
    required this.id,
    required this.name,
    required this.defaultEndpoint,
    required this.defaultRegion,
    required this.pathStyle,
  });

  final String id;
  final String name;
  final String defaultEndpoint;
  final String defaultRegion;
  final bool pathStyle;

  static const List<S3Preset> all = [
    S3Preset(
      id: 'aws',
      name: 'Amazon S3',
      defaultEndpoint: 'https://s3.amazonaws.com',
      defaultRegion: 'us-east-1',
      pathStyle: false,
    ),
    S3Preset(
      id: 'aliyun',
      name: '阿里云 OSS',
      defaultEndpoint: 'https://oss-cn-hangzhou.aliyuncs.com',
      defaultRegion: 'cn-hangzhou',
      pathStyle: false,
    ),
    S3Preset(
      id: 'tencent',
      name: '腾讯云 COS',
      defaultEndpoint: 'https://cos.ap-guangzhou.myqcloud.com',
      defaultRegion: 'ap-guangzhou',
      pathStyle: false,
    ),
    S3Preset(
      id: 'qiniu',
      name: '七牛云 Kodo',
      defaultEndpoint: 'https://s3-cn-east-1.qiniucs.com',
      defaultRegion: 'cn-east-1',
      pathStyle: true,
    ),
    S3Preset(
      id: 'minio',
      name: '自定义 / MinIO',
      defaultEndpoint: 'http://localhost:9000',
      defaultRegion: 'us-east-1',
      pathStyle: true,
    ),
  ];

  static S3Preset? findById(String id) =>
      all.where((p) => p.id == id).firstOrNull;
}
