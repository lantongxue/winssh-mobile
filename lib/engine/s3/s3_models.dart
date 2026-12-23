/// S3 对象存储数据模型（与桌面端 `S3Service` / `FileEntry` 口径对齐）。
library;

/// S3 浏览器条目类型：存储桶（根模式）、虚拟目录前缀、对象文件。
enum S3EntryKind { bucket, dir, file }

/// S3 对象浏览器列表条目。
class S3Entry {
  const S3Entry({
    required this.name,
    required this.path,
    required this.bucket,
    required this.key,
    required this.kind,
    this.size = 0,
    this.modified,
    this.etag,
    this.contentType,
    this.storageClass,
  });

  /// 展示名称（不含收尾 `/`）。
  final String name;

  /// 规整后的面板路径：固定桶模式如 `/releases/v2.4`，根模式如 `/my-bucket/releases/v2.4`。
  final String path;

  /// 所属存储桶名称。
  final String bucket;

  /// 桶内对象 key：存储桶本身为空串，目录前缀以 `/` 结尾，文件不含前导 `/`。
  final String key;

  final S3EntryKind kind;
  final int size;
  final DateTime? modified;
  final String? etag;
  final String? contentType;
  final String? storageClass;

  bool get isBucket => kind == S3EntryKind.bucket;
  bool get isDir => kind == S3EntryKind.dir;
  bool get isFile => kind == S3EntryKind.file;

  /// `s3://bucket/key` 形式的标准 S3 URI。
  String get s3Uri => key.isEmpty ? 's3://$bucket' : 's3://$bucket/$key';

  /// 文件扩展名（大写，如 `APK` / `JSON`；目录或无扩展名返回空串）。
  String get extensionBadge {
    if (!isFile) return '';
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot >= name.length - 1) return '';
    final ext = name.substring(dot + 1).toUpperCase();
    return ext.length > 6 ? ext.substring(0, 6) : ext;
  }
}

/// S3 对象的完整 HEAD 元数据（对象详情弹层使用）。
class S3ObjectDetail {
  const S3ObjectDetail({
    required this.bucket,
    required this.key,
    required this.size,
    this.modified,
    this.etag,
    this.contentType,
    this.storageClass,
    this.metadata = const {},
  });

  final String bucket;
  final String key;
  final int size;
  final DateTime? modified;
  final String? etag;
  final String? contentType;
  final String? storageClass;
  final Map<String, String> metadata;

  String get s3Uri => 's3://$bucket/$key';
}

/// S3 连接测试结果。
class S3TestResult {
  const S3TestResult({
    required this.latencyMs,
    this.bucketCount,
    this.bucket,
  });

  final int latencyMs;

  /// 根模式测试时返回的存储桶总数。
  final int? bucketCount;

  /// 固定桶测试时验证的桶名。
  final String? bucket;
}
