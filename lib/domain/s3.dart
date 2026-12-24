/// S3 主机预设、Region 推断、端点解析与面板路径规整。
///
/// 与桌面端 `winssh-domain/src/settings/s3.rs` 及 `winssh-s3/src/presets.rs`
/// 逐条对齐，确保 `hosts.s3_settings` 与行为口径两端一致。
library;

import 'enums.dart';

/// 一家 S3 服务商的出厂预设（主机表单 6 档）。
///
/// 预设 id 是落库的稳定键，只能新增、不能改名。
class S3HostPreset {
  const S3HostPreset({
    required this.id,
    required this.defaultEndpoint,
    required this.defaultRegion,
    required this.addressing,
  });

  /// 落库的稳定键：`"custom" | "aws" | "aliyun" | "tencent" | "qiniu" | "minio"`。
  final String id;

  /// 默认端点地址；`"custom"` 为空串（由用户自填）。
  final String defaultEndpoint;

  /// 默认 Region；空串 = 留空走 [inferS3Region] 从端点推断。
  final String defaultRegion;

  /// 默认寻址风格（阿里云 OSS / 腾讯云 COS / 七牛云 Kodo 需虚拟主机风格）。
  final S3Addressing addressing;

  static const S3HostPreset custom = S3HostPreset(
    id: 'custom',
    defaultEndpoint: '',
    defaultRegion: '',
    addressing: S3Addressing.auto,
  );

  static const S3HostPreset aws = S3HostPreset(
    id: 'aws',
    defaultEndpoint: 'https://s3.amazonaws.com',
    defaultRegion: 'us-east-1',
    addressing: S3Addressing.auto,
  );

  static const S3HostPreset aliyun = S3HostPreset(
    id: 'aliyun',
    defaultEndpoint: 'https://oss-cn-hangzhou.aliyuncs.com',
    defaultRegion: '',
    addressing: S3Addressing.virtualHost,
  );

  static const S3HostPreset tencent = S3HostPreset(
    id: 'tencent',
    defaultEndpoint: 'https://cos.ap-guangzhou.myqcloud.com',
    defaultRegion: '',
    addressing: S3Addressing.virtualHost,
  );

  static const S3HostPreset qiniu = S3HostPreset(
    id: 'qiniu',
    defaultEndpoint: 'https://s3.cn-east-1.qiniucs.com',
    defaultRegion: 'cn-east-1',
    addressing: S3Addressing.virtualHost,
  );

  static const S3HostPreset minio = S3HostPreset(
    id: 'minio',
    defaultEndpoint: 'http://127.0.0.1:9000',
    defaultRegion: '',
    addressing: S3Addressing.auto,
  );

  /// 全部 6 档预设，顺序与桌面端 `winssh-s3::presets::ALL` 完全一致。
  static const List<S3HostPreset> all = [
    custom,
    aws,
    aliyun,
    tencent,
    qiniu,
    minio,
  ];

  static S3HostPreset byId(String id) {
    final key = id.trim().toLowerCase();
    for (final p in all) {
      if (p.id == key) return p;
    }
    return custom;
  }
}

/// 从端点地址推断签名用的 Region（与桌面端 `infer_region` 同口径）。
///
/// - `oss-cn-hangzhou.aliyuncs.com` → `oss-cn-hangzhou`
/// - `cos.ap-guangzhou.myqcloud.com` → `ap-guangzhou`
/// - `s3.us-east-1.amazonaws.com` → `us-east-1`；`s3.amazonaws.com` → `us-east-1`
/// - `s3.cn-north-1.amazonaws.com.cn` → `cn-north-1`
/// - `s3.cn-east-1.qiniucs.com` / `s3-cn-east-1.qiniucs.com` → `cn-east-1`
/// - 纯 IP / 自定义域名 → `null`
String? inferS3Region(String endpoint) {
  var host = endpoint.trim();
  while (host.endsWith('/')) {
    host = host.substring(0, host.length - 1);
  }
  final schemeIdx = host.indexOf('://');
  if (schemeIdx >= 0) {
    host = host.substring(schemeIdx + 3);
  }
  final slashIdx = host.indexOf(RegExp(r'[/?#]'));
  if (slashIdx >= 0) {
    host = host.substring(0, slashIdx);
  }
  // 去掉端口（IPv4 或域名 :port；不含 IPv6 方括号）。
  if (!host.startsWith('[')) {
    final colonIdx = host.indexOf(':');
    if (colonIdx >= 0) {
      host = host.substring(0, colonIdx);
    }
  }
  host = host.trim().toLowerCase();
  if (host.isEmpty) return null;

  // 纯 IPv4 无地域可推断。
  final parts = host.split('.');
  if (parts.length == 4 &&
      parts.every((s) {
        final v = int.tryParse(s);
        return v != null && v >= 0 && v <= 255;
      })) {
    return null;
  }

  final segments = parts.where((s) => s.isNotEmpty).toList(growable: false);
  // oss-cn-hangzhou.aliyuncs.com / oss-cn-hangzhou-internal.aliyuncs.com
  if (segments.length == 3 &&
      segments[1] == 'aliyuncs' &&
      segments[2] == 'com' &&
      segments[0].startsWith('oss-')) {
    return _stripInternalSuffix(segments[0]);
  }
  // s3.oss-cn-hangzhou.aliyuncs.com 或 <bucket>.oss-cn-hangzhou.aliyuncs.com
  if (segments.length == 4 &&
      segments[2] == 'aliyuncs' &&
      segments[3] == 'com' &&
      segments[1].startsWith('oss-')) {
    return _stripInternalSuffix(segments[1]);
  }
  // cos.ap-guangzhou.myqcloud.com
  if (segments.length == 4 &&
      segments[0] == 'cos' &&
      segments[2] == 'myqcloud' &&
      segments[3] == 'com') {
    return segments[1];
  }
  // obs.cn-north-4.myhuaweicloud.com
  if (segments.length == 4 &&
      segments[0] == 'obs' &&
      segments[2] == 'myhuaweicloud' &&
      segments[3] == 'com') {
    return segments[1];
  }
  // <account>.r2.cloudflarestorage.com
  if (segments.length >= 3 &&
      segments[segments.length - 2] == 'cloudflarestorage' &&
      segments[segments.length - 1] == 'com' &&
      segments[segments.length - 3] == 'r2') {
    return 'auto';
  }
  // s3.us-west-004.backblazeb2.com
  if (segments.length == 4 &&
      segments[0] == 's3' &&
      segments[2] == 'backblazeb2' &&
      segments[3] == 'com') {
    return segments[1];
  }
  // amazonaws / qiniucs 前一段即 region。
  final idx = segments.indexWhere((s) => s == 'amazonaws' || s == 'qiniucs');
  if (idx > 0) {
    final segment = segments[idx - 1];
    return _s3RegionOf(segment) ?? segment;
  }
  return null;
}

String _stripInternalSuffix(String region) {
  const suffix = '-internal';
  if (region.endsWith(suffix) && region.length > suffix.length) {
    return region.substring(0, region.length - suffix.length);
  }
  return region;
}

String? _s3RegionOf(String segment) {
  if (segment == 's3') return 'us-east-1';
  if (segment.startsWith('s3.') && segment.length > 3) {
    return segment.substring(3);
  }
  if (segment.startsWith('s3-') && segment.length > 3) {
    return segment.substring(3);
  }
  return null;
}

/// 最终签名用的 Region：显式填写优先，留空则从端点推断，推不出回落 `us-east-1`。
String resolveS3Region(String region, String endpoint) {
  final trimmed = region.trim();
  if (trimmed.isNotEmpty) return trimmed;
  return inferS3Region(endpoint) ?? 'us-east-1';
}

/// 解析后的 S3 端点信息（用于构造 [S3Client] 与展示）。
class ParsedS3Endpoint {
  const ParsedS3Endpoint({
    required this.scheme,
    required this.host,
    required this.port,
    required this.useSSL,
    required this.normalizedUrl,
  });

  final String scheme;
  final String host;
  final int? port;
  final bool useSSL;
  final String normalizedUrl;

  /// 简洁的 `host[:port]` 展示文案（用于主机列表副标题）。
  String get displayHost => port != null ? '$host:$port' : host;
}

/// 将用户输入的 S3 Endpoint 拆解为 scheme / host / port；不带 scheme 时默认 `https://`。
///
/// 端点非法或 host 为空时抛出 [FormatException]。
ParsedS3Endpoint parseS3Endpoint(String rawEndpoint, {String region = ''}) {
  var text = rawEndpoint.trim();
  while (text.endsWith('/')) {
    text = text.substring(0, text.length - 1);
  }
  if (text.isEmpty) {
    final r = resolveS3Region(region, '');
    text = 'https://s3.$r.amazonaws.com';
  }
  if (!text.contains('://')) {
    text = 'https://$text';
  }
  final uri = Uri.tryParse(text);
  if (uri == null ||
      uri.host.isEmpty ||
      (uri.scheme != 'http' && uri.scheme != 'https')) {
    throw FormatException('Invalid S3 endpoint: $rawEndpoint');
  }
  final useSSL = uri.scheme == 'https';
  final explicitPort = uri.hasPort ? uri.port : null;
  final normalizedPort =
      explicitPort == null ||
          (useSSL && explicitPort == 443) ||
          (!useSSL && explicitPort == 80)
      ? null
      : explicitPort;
  final normalizedUrl = normalizedPort != null
      ? '${uri.scheme}://${uri.host}:$normalizedPort'
      : '${uri.scheme}://${uri.host}';
  return ParsedS3Endpoint(
    scheme: uri.scheme,
    host: uri.host,
    port: normalizedPort,
    useSSL: useSSL,
    normalizedUrl: normalizedUrl,
  );
}

/// 剥离 scheme 与末尾斜杠后的简洁端点展示字符串（容错，不抛异常）。
String displayS3Endpoint(String rawEndpoint) {
  var text = rawEndpoint.trim();
  while (text.endsWith('/')) {
    text = text.substring(0, text.length - 1);
  }
  final idx = text.indexOf('://');
  if (idx >= 0) {
    text = text.substring(idx + 3);
  }
  return text;
}

/// S3 面板路径词法规整：统一前导 `/`、去掉多余 `/` 与末尾 `/`、折叠 `.` / `..`。
String normalizeS3PanelPath(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty || trimmed == '/') return '/';
  final stack = <String>[];
  for (final seg in trimmed.split('/')) {
    if (seg.isEmpty || seg == '.') continue;
    if (seg == '..') {
      if (stack.isNotEmpty) stack.removeLast();
    } else {
      stack.add(seg);
    }
  }
  return stack.isEmpty ? '/' : '/${stack.join('/')}';
}

/// 判断是否应使用路径风格寻址。
///
/// - 显式 [S3Addressing.path] → 路径风格；
/// - 显式 [S3Addressing.virtualHost] → 虚拟主机风格；
/// - [S3Addressing.auto] → 若提供了已知仅支持虚拟主机风格的云商端点（阿里云 OSS / 腾讯云 COS /
///   七牛云 Kodo / 华为云 OBS），自动切换为虚拟主机风格；其余情况走路径风格（与桌面端对齐）。
bool s3UsesPathStyle(S3Addressing addressing, {String endpoint = ''}) {
  switch (addressing) {
    case S3Addressing.path:
      return true;
    case S3Addressing.virtualHost:
      return false;
    case S3Addressing.auto:
      return !_requiresVirtualHostEndpoint(endpoint);
  }
}

bool _requiresVirtualHostEndpoint(String rawEndpoint) {
  var host = rawEndpoint.trim().toLowerCase();
  if (host.isEmpty) return false;
  final schemeIdx = host.indexOf('://');
  if (schemeIdx >= 0) host = host.substring(schemeIdx + 3);
  final slashIdx = host.indexOf(RegExp(r'[/?#]'));
  if (slashIdx >= 0) host = host.substring(0, slashIdx);
  if (!host.startsWith('[')) {
    final colonIdx = host.indexOf(':');
    if (colonIdx >= 0) host = host.substring(0, colonIdx);
  }
  return host.endsWith('.aliyuncs.com') ||
      host.endsWith('.myqcloud.com') ||
      host.endsWith('.qiniucs.com') ||
      host.endsWith('.myhuaweicloud.com');
}
