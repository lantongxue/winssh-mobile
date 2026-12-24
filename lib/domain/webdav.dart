/// WebDAV 端点解析、挂载点折算、路径规整与认证标签。
///
/// 与桌面端 `winssh-domain/src/settings/webdav.rs` 及
/// `winssh-webdav/src/client.rs` 保持一致的路径与认证口径，
/// 确保 `hosts.webdav_settings` 与行为在移动端和桌面端完全互通。
library;

import 'enums.dart';

/// 解析后的 WebDAV 端点信息（用于构造 `webdav_client_plus` 客户端与展示）。
class ParsedWebdavEndpoint {
  const ParsedWebdavEndpoint({
    required this.scheme,
    required this.host,
    required this.port,
    required this.mount,
    required this.origin,
    required this.normalizedUrl,
  });

  final String scheme;
  final String host;
  final int? port;

  /// 端点 URL 的路径挂载点（已解码、带前导 `/`、不带尾 `/`；站点根为空串）。
  /// 例：`https://dav.jianguoyun.com/dav/` → `/dav`。
  final String mount;

  /// `scheme://host[:port]`（不带路径与尾 `/`）。
  final String origin;

  /// `scheme://host[:port][encodedMount]`（不带尾 `/`），直接交给 `WebdavClient.url`。
  final String normalizedUrl;

  bool get useSSL => scheme == 'https';

  /// 简洁的 `host[:port][mount]` 展示文案。
  String get displayEndpoint {
    final authority = port != null ? '$host:$port' : host;
    return mount.isEmpty ? authority : '$authority$mount';
  }
}

/// 将用户输入的 WebDAV 端点拆解为 origin / mount / normalizedUrl；
/// 不带 scheme 时默认 `https://`（与桌面端 `WebdavClient::new` 同口径）。
///
/// 端点为空或格式非法时抛出 [FormatException]。
ParsedWebdavEndpoint parseWebdavEndpoint(String rawEndpoint) {
  var text = rawEndpoint.trim();
  if (text.isEmpty) {
    throw const FormatException('WebDAV endpoint is empty');
  }
  if (!text.contains('://')) {
    text = 'https://$text';
  }
  final uri = Uri.tryParse(text);
  if (uri == null ||
      uri.host.isEmpty ||
      (uri.scheme != 'http' && uri.scheme != 'https')) {
    throw FormatException('Invalid WebDAV endpoint: $rawEndpoint');
  }

  final useSSL = uri.scheme == 'https';
  final explicitPort = uri.hasPort ? uri.port : null;
  final normalizedPort =
      explicitPort == null ||
          (useSSL && explicitPort == 443) ||
          (!useSSL && explicitPort == 80)
      ? null
      : explicitPort;

  final hostPart = uri.host.contains(':') ? '[${uri.host}]' : uri.host;
  final origin = normalizedPort != null
      ? '${uri.scheme}://$hostPart:$normalizedPort'
      : '${uri.scheme}://$hostPart';

  final mount = webdavMountOf(uri.path);
  final encodedMount = mount.isEmpty
      ? ''
      : '/${mount.substring(1).split('/').map(Uri.encodeComponent).join('/')}';

  return ParsedWebdavEndpoint(
    scheme: uri.scheme,
    host: uri.host,
    port: normalizedPort,
    mount: mount,
    origin: origin,
    normalizedUrl: '$origin$encodedMount',
  );
}

/// 端点 URL 路径 → 挂载点（解码、折叠、去尾 `/`；站点根为空串）。
String webdavMountOf(String rawUrlPath) {
  final decoded = _percentDecodeSafe(rawUrlPath);
  final norm = normalizeWebdavPanelPath(decoded);
  return norm == '/' ? '' : norm;
}

/// 剥离 scheme 与末尾斜杠后的简洁端点展示字符串（容错，不抛异常）。
String displayWebdavEndpoint(String rawEndpoint) {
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

/// WebDAV 面板路径词法规整：统一前导 `/`、去掉多余 `/` 与末尾 `/`、折叠 `.` / `..`。
String normalizeWebdavPanelPath(String raw) {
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

/// 主机表单里的「根目录」折成面板起始目录（与桌面端 `home_within` 同口径）。
///
/// 若用户误把服务端完整路径（如端点 `https://host/dav`，根目录 `/dav/备份`）
/// 填入根目录，则自动按整段剥掉挂载点前缀，避免拼成 `/dav/dav/备份`。
String webdavHomeWithin(String mount, String root) {
  final normRoot = normalizeWebdavPanelPath(root);
  if (mount.isEmpty) return normRoot;
  if (normRoot == mount) return '/';
  if (normRoot.startsWith('$mount/')) {
    return normRoot.substring(mount.length);
  }
  return normRoot;
}

/// 将服务端返回的 href（绝对 URL 或站点绝对路径）按挂载点折回面板路径。
///
/// 挂载点按整段剥离：挂载点 `/dav` 不会误剥 `/dav2/x`。
String webdavPanelOfHref(String mount, String href) {
  var rawPath = href.trim();
  final schemeIdx = rawPath.indexOf('://');
  if (schemeIdx >= 0) {
    final slashIdx = rawPath.indexOf('/', schemeIdx + 3);
    rawPath = slashIdx >= 0 ? rawPath.substring(slashIdx) : '/';
  }
  final qIdx = rawPath.indexOf(RegExp(r'[?#]'));
  if (qIdx >= 0) {
    rawPath = rawPath.substring(0, qIdx);
  }
  final decoded = normalizeWebdavPanelPath(_percentDecodeSafe(rawPath));
  if (mount.isEmpty) return decoded;
  if (decoded == mount) return '/';
  if (decoded.startsWith('$mount/')) {
    return decoded.substring(mount.length);
  }
  return decoded;
}

/// 界面上展示的 WebDAV 认证标签（与桌面端 `AuthMode::label` 同口径，协议名不译）。
String webdavAuthLabel(WebdavAuthMode mode) => switch (mode) {
  WebdavAuthMode.auto => 'WebDAV',
  WebdavAuthMode.basic => 'WebDAV (Basic)',
  WebdavAuthMode.digest => 'WebDAV (Digest)',
};

String _percentDecodeSafe(String raw) {
  try {
    return Uri.decodeComponent(raw);
  } on ArgumentError {
    return raw;
  } on FormatException {
    return raw;
  }
}
