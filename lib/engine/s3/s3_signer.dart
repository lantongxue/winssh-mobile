/// 纯 Dart AWS Signature Version 4 (`AWS4-HMAC-SHA256`) 签名器与 RFC 3986 编码器。
///
/// 严格遵循 AWS S3 Signature Version 4 规范，兼容所有主流 S3 协议对象存储：
/// - Amazon S3
/// - 阿里云 OSS（Virtual-Hosted-Style / S3 兼容协议）
/// - 腾讯云 COS
/// - 七牛云 Kodo
/// - Cloudflare R2 / 华为云 OBS / Backblaze B2
/// - MinIO / Ceph RGW / RustFS 等自建服务
///
/// 核心不变式（避免第三方 minio-dart 的历史签名缺陷）：
/// 1. 空路径统一规范为 `/`（彻底解决 Virtual-Hosted 根列举与 ListBuckets 签名错位）；
/// 2. 路径段与查询参数统一使用 RFC 3986 UTF-8 大写百分号编码（空格=%20，`~` 不编码）；
/// 3. 请求头先全量转小写、值压缩空白、按小写键字典序排序后再参与签名，忽略易变传输头；
/// 4. 全部 HMAC / SHA-256 运算均以 UTF-8 字节输入（不误用 `.codeUnits`）。
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

/// AWS SigV4 算法标识（阿里云 OSS S3 兼容层亦严格要求此值）。
const String s3SigV4Algorithm = 'AWS4-HMAC-SHA256';

/// 预签名 URL 固定使用的未签名载荷标记。
const String s3UnsignedPayload = 'UNSIGNED-PAYLOAD';

/// 空字节数组（`Uint8List(0)` / 空串）的 SHA-256 十六进制摘要。
const String s3EmptyPayloadSha256 =
    'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';

/// 不参与 SigV4 签名的易变传输层请求头（全小写）。
const Set<String> _ignoredSignedHeaders = {
  'authorization',
  'user-agent',
  'accept-encoding',
  'connection',
  'expect',
  'transfer-encoding',
  'content-length',
};

/// RFC 3986 UTF-8 百分号编码（AWS SigV4 `UriEncode` 规范）。
///
/// 仅保留未保留字符 `A-Z a-z 0-9 - _ . ~`；[encodeSlash] 为 `false` 时保留 `/`。
/// 其余所有 UTF-8 字节编码为大写 `%XX`（空格编码为 `%20`，绝不编码为 `+`）。
String s3UriEncode(String input, {bool encodeSlash = true}) {
  if (input.isEmpty) return '';
  final bytes = utf8.encode(input);
  final out = StringBuffer();
  for (final b in bytes) {
    final isUpper = b >= 0x41 && b <= 0x5A; // A-Z
    final isLower = b >= 0x61 && b <= 0x7A; // a-z
    final isDigit = b >= 0x30 && b <= 0x39; // 0-9
    final isUnreserved =
        isUpper ||
        isLower ||
        isDigit ||
        b == 0x2D || // -
        b == 0x5F || // _
        b == 0x2E || // .
        b == 0x7E; // ~
    if (isUnreserved || (!encodeSlash && b == 0x2F)) {
      out.writeCharCode(b);
    } else {
      out.write('%');
      out.write(b.toRadixString(16).toUpperCase().padLeft(2, '0'));
    }
  }
  return out.toString();
}

/// 将路径段编码为带前导 `/` 的规范 URI 路径。
///
/// - 空段列表返回 `'/'`（绝不返回空串）；
/// - `['dir', '']` 返回 `'/dir/'`（保留目录占位对象尾斜杠）；
/// - 每段均执行 RFC 3986 编码，使 wire 请求路径与 `CanonicalURI` 逐字节一致。
String s3EncodePath(Iterable<String> segments) {
  final list = segments.toList(growable: false);
  if (list.isEmpty) return '/';
  final encoded = list
      .map((seg) => s3UriEncode(seg, encodeSlash: true))
      .join('/');
  return '/$encoded';
}

/// 编码 `x-amz-copy-source` 头（保留 `/` 分隔符，对桶名与对象各段 RFC 3986 编码）。
String s3EncodeCopySource(String bucket, String key) {
  final b = s3UriEncode(bucket, encodeSlash: true);
  final k = key
      .split('/')
      .map((seg) => s3UriEncode(seg, encodeSlash: true))
      .join('/');
  return '/$b/$k';
}

/// 构造 AWS SigV4 `CanonicalQueryString`（同时可直出为 HTTP wire 查询串）。
///
/// 对所有键值对执行 RFC 3986 编码后，先按键编码值、再按值编码值升序排序，
/// 统一输出 `key=value`（空值输出 `key=`），以 `&` 连接。
String s3CanonicalQueryString(Iterable<MapEntry<String, String>> params) {
  final encoded = <MapEntry<String, String>>[];
  for (final entry in params) {
    encoded.add(
      MapEntry(
        s3UriEncode(entry.key, encodeSlash: true),
        s3UriEncode(entry.value, encodeSlash: true),
      ),
    );
  }
  if (encoded.isEmpty) return '';
  encoded.sort((a, b) {
    final kc = a.key.compareTo(b.key);
    return kc != 0 ? kc : a.value.compareTo(b.value);
  });
  return encoded.map((e) => '${e.key}=${e.value}').join('&');
}

/// 计算字节数组的 SHA-256 小写十六进制摘要（空载荷直接返回常量）。
String s3Sha256Hex(List<int> bytes) {
  if (bytes.isEmpty) return s3EmptyPayloadSha256;
  return sha256.convert(bytes).toString();
}

/// 计算 UTF-8 字符串的 SHA-256 小写十六进制摘要。
String s3Sha256StringHex(String text) {
  if (text.isEmpty) return s3EmptyPayloadSha256;
  return sha256.convert(utf8.encode(text)).toString();
}

/// 格式化为 AWS SigV4 长时间戳 `YYYYMMDDTHHMMSSZ`（UTC）。
String s3FormatAmzDate(DateTime date) {
  final utc = date.toUtc();
  final y = utc.year.toString().padLeft(4, '0');
  final mo = utc.month.toString().padLeft(2, '0');
  final d = utc.day.toString().padLeft(2, '0');
  final h = utc.hour.toString().padLeft(2, '0');
  final mi = utc.minute.toString().padLeft(2, '0');
  final s = utc.second.toString().padLeft(2, '0');
  return '$y$mo${d}T$h$mi${s}Z';
}

/// 格式化为 AWS SigV4 短日期 `YYYYMMDD`（UTC）。
String s3FormatShortDate(DateTime date) {
  final utc = date.toUtc();
  final y = utc.year.toString().padLeft(4, '0');
  final mo = utc.month.toString().padLeft(2, '0');
  final d = utc.day.toString().padLeft(2, '0');
  return '$y$mo$d';
}

/// 规范化请求头值：去掉首尾空白并将连续水平空白折叠为单个空格（SigV4 `trimall`）。
String s3TrimHeaderValue(String value) =>
    value.trim().replaceAll(RegExp(r'[ \t]+'), ' ');

List<int> _hmacSha256(List<int> key, List<int> data) =>
    Hmac(sha256, key).convert(data).bytes;

String _hmacSha256Hex(List<int> key, List<int> data) =>
    Hmac(sha256, key).convert(data).toString();

/// 派生 AWS SigV4 签名密钥：`HMAC(HMAC(HMAC(HMAC("AWS4"+SK, date), region), service), "aws4_request")`。
List<int> s3DeriveSigningKey({
  required String secretKey,
  required String shortDate,
  required String region,
  String service = 's3',
}) {
  final kDate = _hmacSha256(
    utf8.encode('AWS4$secretKey'),
    utf8.encode(shortDate),
  );
  final kRegion = _hmacSha256(kDate, utf8.encode(region));
  final kService = _hmacSha256(kRegion, utf8.encode(service));
  return _hmacSha256(kService, utf8.encode('aws4_request'));
}

/// Header 签名结果（同时暴露中间产物以便测试对照 AWS 官方测试向量）。
class S3SignedHeaders {
  const S3SignedHeaders({
    required this.authorization,
    required this.amzDate,
    required this.payloadHash,
    required this.signedHeaderNames,
    required this.canonicalRequest,
    required this.stringToSign,
    required this.signature,
    this.sessionToken,
  });

  final String authorization;
  final String amzDate;
  final String payloadHash;
  final List<String> signedHeaderNames;
  final String canonicalRequest;
  final String stringToSign;
  final String signature;
  final String? sessionToken;

  /// 实际需附加到 HTTP 请求上的认证头（全小写键）。
  Map<String, String> get authHeaders => {
    'x-amz-date': amzDate,
    'x-amz-content-sha256': payloadHash,
    if (sessionToken != null && sessionToken!.isNotEmpty)
      'x-amz-security-token': sessionToken!,
    'authorization': authorization,
  };
}

/// 计算 AWS SigV4 Header 签名（`Authorization: AWS4-HMAC-SHA256 ...`）。
///
/// [canonicalUri] 必须已是 RFC 3986 编码后的路径（空串会自动回落 `'/'`）；
/// [headers] 中必须包含 `host`（大小写不敏感，内部自动统一转小写并去重排序）。
S3SignedHeaders signS3Request({
  required String method,
  required String canonicalUri,
  Iterable<MapEntry<String, String>> queryParams = const [],
  required Map<String, String> headers,
  required String payloadHash,
  required String accessKey,
  required String secretKey,
  required String region,
  String? sessionToken,
  required DateTime timestamp,
  String service = 's3',
}) {
  final utc = timestamp.toUtc();
  final amzDate = s3FormatAmzDate(utc);
  final shortDate = s3FormatShortDate(utc);
  final normalizedUri = canonicalUri.isEmpty
      ? '/'
      : (canonicalUri.startsWith('/') ? canonicalUri : '/$canonicalUri');
  final canonicalQuery = s3CanonicalQueryString(queryParams);

  // 合并请求头（统一小写键 + 忽略易变传输头）。
  final normalized = <String, List<String>>{};
  void putHeader(String key, String value) {
    final lower = key.trim().toLowerCase();
    if (lower.isEmpty || _ignoredSignedHeaders.contains(lower)) return;
    normalized.putIfAbsent(lower, () => <String>[]).add(s3TrimHeaderValue(value));
  }

  for (final entry in headers.entries) {
    putHeader(entry.key, entry.value);
  }
  // 覆盖/注入 SigV4 必需头，避免调用方重复传入导致双份。
  normalized['x-amz-date'] = [amzDate];
  normalized['x-amz-content-sha256'] = [payloadHash];
  if (sessionToken != null && sessionToken.isNotEmpty) {
    normalized['x-amz-security-token'] = [s3TrimHeaderValue(sessionToken)];
  }

  final signedKeys = normalized.keys.toList()..sort();
  final canonicalHeadersBuf = StringBuffer();
  for (final key in signedKeys) {
    canonicalHeadersBuf
      ..write(key)
      ..write(':')
      ..write(normalized[key]!.join(','))
      ..write('\n');
  }
  final signedHeadersStr = signedKeys.join(';');

  final canonicalRequest =
      '${method.toUpperCase()}\n'
      '$normalizedUri\n'
      '$canonicalQuery\n'
      '$canonicalHeadersBuf\n'
      '$signedHeadersStr\n'
      '$payloadHash';

  final scope = '$shortDate/$region/$service/aws4_request';
  final stringToSign =
      '$s3SigV4Algorithm\n'
      '$amzDate\n'
      '$scope\n'
      '${s3Sha256StringHex(canonicalRequest)}';

  final signingKey = s3DeriveSigningKey(
    secretKey: secretKey,
    shortDate: shortDate,
    region: region,
    service: service,
  );
  final signature = _hmacSha256Hex(signingKey, utf8.encode(stringToSign));
  final authorization =
      '$s3SigV4Algorithm '
      'Credential=$accessKey/$scope, '
      'SignedHeaders=$signedHeadersStr, '
      'Signature=$signature';

  return S3SignedHeaders(
    authorization: authorization,
    amzDate: amzDate,
    payloadHash: payloadHash,
    signedHeaderNames: signedKeys,
    canonicalRequest: canonicalRequest,
    stringToSign: stringToSign,
    signature: signature,
    sessionToken: sessionToken,
  );
}

/// 生成 AWS SigV4 查询参数预签名 URL（如 GET 临时外链）。
///
/// 遵循 S3 预签名规范：仅签 `host` 头、载荷摘要固定为 `UNSIGNED-PAYLOAD`、
/// 查询参数按 RFC 3986 编码并升序排列，最后追加 `&X-Amz-Signature=...`。
String presignS3Url({
  required String method,
  required String scheme,
  required String hostHeader,
  required String canonicalUri,
  Iterable<MapEntry<String, String>> queryParams = const [],
  required String accessKey,
  required String secretKey,
  required String region,
  String? sessionToken,
  required DateTime timestamp,
  required int expiresSeconds,
  String service = 's3',
}) {
  if (accessKey.isEmpty || secretKey.isEmpty) {
    throw ArgumentError('Credentials are required for presigned URL');
  }
  if (expiresSeconds < 1 || expiresSeconds > 604800) {
    throw RangeError.range(expiresSeconds, 1, 604800, 'expiresSeconds');
  }

  final utc = timestamp.toUtc();
  final amzDate = s3FormatAmzDate(utc);
  final shortDate = s3FormatShortDate(utc);
  final scope = '$shortDate/$region/$service/aws4_request';
  final normalizedUri = canonicalUri.isEmpty
      ? '/'
      : (canonicalUri.startsWith('/') ? canonicalUri : '/$canonicalUri');
  final normalizedHost = hostHeader.trim().toLowerCase();

  final allParams = <MapEntry<String, String>>[
    ...queryParams,
    const MapEntry('X-Amz-Algorithm', s3SigV4Algorithm),
    MapEntry('X-Amz-Credential', '$accessKey/$scope'),
    MapEntry('X-Amz-Date', amzDate),
    MapEntry('X-Amz-Expires', '$expiresSeconds'),
    const MapEntry('X-Amz-SignedHeaders', 'host'),
    if (sessionToken != null && sessionToken.isNotEmpty)
      MapEntry('X-Amz-Security-Token', sessionToken),
  ];

  final canonicalQuery = s3CanonicalQueryString(allParams);
  final canonicalRequest =
      '${method.toUpperCase()}\n'
      '$normalizedUri\n'
      '$canonicalQuery\n'
      'host:$normalizedHost\n'
      '\n'
      'host\n'
      '$s3UnsignedPayload';

  final stringToSign =
      '$s3SigV4Algorithm\n'
      '$amzDate\n'
      '$scope\n'
      '${s3Sha256StringHex(canonicalRequest)}';

  final signingKey = s3DeriveSigningKey(
    secretKey: secretKey,
    shortDate: shortDate,
    region: region,
    service: service,
  );
  final signature = _hmacSha256Hex(signingKey, utf8.encode(stringToSign));

  return '$scheme://$normalizedHost$normalizedUri'
      '?$canonicalQuery&X-Amz-Signature=$signature';
}
