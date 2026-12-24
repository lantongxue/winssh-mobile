/// WebDAV 协议全链路测试：
/// 1. 领域工具（端点解析、挂载点剥离、路径规整、href 折算）；
/// 2. 真实 `DartWebdavApi`（基于 `webdav_client_plus`）+ `DartTransfersApi`
///    对接本地 loopback WebDAV 服务器：
///    - Basic Auth + 挂载点 `/dav` + 中文/空格/`#` 文件名 CRUD + PROPFIND/MKCOL/MOVE/DELETE/配额；
///    - `Auto` 与显式 `Digest`（RFC 7616 SHA-256）认证协商 + 流式上传 nonce 预热；
///    - 跨域 302 下载直链（Alist / Seafile 语义）自动剥离凭据跟随；
///    - 匿名访问与常见 HTTP 错误码文案；
/// 3. SQLite 持久化、`HostEditPage` 表单创建与测试连接、`SessionsController` 持久会话、
///    以及 `WebdavPage` 手机/平板（经典 / 液态玻璃 / HyperOS）端到端 UI 验证。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/app.dart';
import 'package:winssh/domain/enums.dart';
import 'package:winssh/domain/models.dart';
import 'package:winssh/domain/webdav.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/dart_engine.dart';
import 'package:winssh/engine/file_store_base.dart';
import 'package:winssh/engine/ssh/dart_ssh_api.dart';
import 'package:winssh/engine/transfers/dart_transfers_api.dart';
import 'package:winssh/engine/webdav/dart_webdav_api.dart';
import 'package:winssh/db/database.dart';
import 'package:winssh/features/hosts/host_browser.dart';
import 'package:winssh/features/sessions/sessions_page.dart';
import 'package:winssh/features/webdav/webdav_page.dart';
import 'package:winssh/l10n/translations.dart';
import 'package:winssh/routes.dart';
import 'package:winssh/shell/shell_controller.dart';
import 'package:winssh/state/downloads_controller.dart';
import 'package:winssh/state/hosts_controller.dart';
import 'package:winssh/state/sessions_controller.dart';
import 'package:winssh/state/settings_controller.dart';
import 'package:winssh/state/transfers_controller.dart';
import 'package:winssh/ui/style.dart';
import 'package:winssh/ui/theme.dart';

// ── 本地模拟 WebDAV 服务端（支持 Basic / RFC 7616 Digest / 匿名 / 挂载点）──

enum _MockAuthKind { none, basic, digest }

class _MockEntry {
  _MockEntry({
    required this.isDir,
    this.bytes,
    this.contentType = 'application/octet-stream',
    DateTime? modified,
    this.etag,
  }) : modified = modified ?? DateTime.utc(2026, 12, 24, 12, 0, 0);

  final bool isDir;
  Uint8List? bytes;
  String contentType;
  DateTime modified;
  String? etag;
}

class _MockWebdavServer {
  _MockWebdavServer({
    required this.mount,
    required this.authKind,
    this.allowOptionsWithoutAuth = false,
    this.redirectDownloadsTo,
  });

  final String mount; // e.g. '/dav' or ''
  final _MockAuthKind authKind;
  static const String user = 'alice';
  static const String password = 's3cr3t';
  final bool allowOptionsWithoutAuth;
  String? redirectDownloadsTo;

  static const _realm = 'winssh-test';
  static const _nonce = 'abc123nonce456';

  late HttpServer _server;
  final Map<String, _MockEntry> nodes = {};
  final List<String> receivedAuthHeaders = [];
  bool sawBasicHeader = false;

  String get endpointUrl => 'http://127.0.0.1:${_server.port}$mount';
  int get port => _server.port;

  Future<void> start() async {
    nodes['/'] = _MockEntry(isDir: true);
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen(_handleRequest);
  }

  Future<void> close() => _server.close(force: true);

  String? _panelPathFromUri(Uri uri) {
    final decoded = normalizeWebdavPanelPath(
      Uri.decodeComponent(uri.path),
    );
    if (mount.isEmpty) return decoded;
    if (decoded == mount) return '/';
    if (decoded.startsWith('$mount/')) {
      return decoded.substring(mount.length);
    }
    return null;
  }

  String _hrefFor(String panelPath, {required bool isDir}) {
    final full = panelPath == '/' ? (mount.isEmpty ? '/' : mount) : '$mount$panelPath';
    final segs = full.split('/').where((s) => s.isNotEmpty).map(Uri.encodeComponent);
    final base = '/${segs.join('/')}';
    if (isDir && !base.endsWith('/')) return '$base/';
    return base;
  }

  bool _checkAuth(HttpRequest req) {
    if (authKind == _MockAuthKind.none) return true;
    if (allowOptionsWithoutAuth && req.method == 'OPTIONS') return true;
    final auth = req.headers.value(HttpHeaders.authorizationHeader);
    if (auth != null) {
      receivedAuthHeaders.add(auth);
      if (auth.toLowerCase().startsWith('basic ')) sawBasicHeader = true;
    }

    if (authKind == _MockAuthKind.basic) {
      final expected = 'Basic ${base64Encode(utf8.encode('$user:$password'))}';
      return auth == expected;
    }

    // RFC 7616 Digest (SHA-256)
    if (auth == null || !auth.toLowerCase().startsWith('digest ')) return false;
    final params = <String, String>{};
    for (final m in RegExp(r'(\w+)=(?:"([^"]*)"|([^,\s]+))').allMatches(auth.substring(7))) {
      params[m.group(1)!.toLowerCase()] = m.group(2) ?? m.group(3) ?? '';
    }
    if (params['username'] != user ||
        params['realm'] != _realm ||
        params['nonce'] != _nonce) {
      return false;
    }
    final uri = params['uri'] ?? '';
    final nc = params['nc'] ?? '';
    final cnonce = params['cnonce'] ?? '';
    final qop = params['qop'] ?? '';
    String sha256Hex(String s) => crypto.sha256.convert(utf8.encode(s)).toString();
    final ha1 = sha256Hex('$user:$_realm:$password');
    final ha2 = sha256Hex('${req.method}:$uri');
    final expected = qop.isNotEmpty
        ? sha256Hex('$ha1:$_nonce:$nc:$cnonce:$qop:$ha2')
        : sha256Hex('$ha1:$_nonce:$ha2');
    return params['response'] == expected;
  }

  void _sendUnauthorized(HttpResponse res) {
    res.statusCode = HttpStatus.unauthorized;
    if (authKind == _MockAuthKind.basic) {
      res.headers.set(HttpHeaders.wwwAuthenticateHeader, 'Basic realm="$_realm"');
    } else if (authKind == _MockAuthKind.digest) {
      res.headers.set(
        HttpHeaders.wwwAuthenticateHeader,
        'Digest realm="$_realm", nonce="$_nonce", qop="auth", algorithm=SHA-256',
      );
    }
  }

  Future<void> _handleRequest(HttpRequest req) async {
    final res = req.response;
    try {
      if (!_checkAuth(req)) {
        await req.drain<void>();
        _sendUnauthorized(res);
        await res.close();
        return;
      }

      final panelPath = _panelPathFromUri(req.uri);
      if (panelPath == null) {
        await req.drain<void>();
        res.statusCode = HttpStatus.methodNotAllowed;
        await res.close();
        return;
      }

      switch (req.method) {
        case 'OPTIONS':
          await req.drain<void>();
          res.statusCode = HttpStatus.ok;
          res.headers.set('DAV', '1, 2');
          res.headers.set(
            'Allow',
            'OPTIONS, GET, HEAD, PUT, DELETE, MKCOL, PROPFIND, MOVE',
          );
          await res.close();
          return;

        case 'PROPFIND':
          final bodyText = await utf8.decoder.bind(req).join();
          final depth = req.headers.value('depth') ?? '1';
          final target = nodes[panelPath];
          if (target == null) {
            res.statusCode = HttpStatus.notFound;
            await res.close();
            return;
          }
          final wantsQuota = bodyText.contains('quota-used-bytes');
          final list = <(String, _MockEntry)>[
            (panelPath, target),
          ];
          if (depth != '0' && target.isDir) {
            final prefix = panelPath == '/' ? '/' : '$panelPath/';
            for (final entry in nodes.entries) {
              if (entry.key == panelPath || !entry.key.startsWith(prefix)) {
                continue;
              }
              final rest = entry.key.substring(prefix.length);
              if (rest.isEmpty || rest.contains('/')) continue;
              list.add((entry.key, entry.value));
            }
          }
          final xml = StringBuffer()
            ..writeln('<?xml version="1.0" encoding="utf-8"?>')
            ..writeln('<d:multistatus xmlns:d="DAV:">');
          for (final (p, e) in list) {
            final href = _hrefFor(p, isDir: e.isDir);
            final segs = p.split('/').where((s) => s.isNotEmpty).toList();
            final name = segs.isEmpty ? '' : segs.last;
            xml
              ..writeln('  <d:response>')
              ..writeln('    <d:href>$href</d:href>')
              ..writeln('    <d:propstat>')
              ..writeln('      <d:prop>')
              ..writeln('        <d:displayname>${_xmlEscape(name)}</d:displayname>');
            if (e.isDir) {
              xml.writeln('        <d:resourcetype><d:collection/></d:resourcetype>');
            } else {
              xml
                ..writeln('        <d:resourcetype/>')
                ..writeln('        <d:getcontentlength>${e.bytes?.length ?? 0}</d:getcontentlength>')
                ..writeln('        <d:getcontenttype>${_xmlEscape(e.contentType)}</d:getcontenttype>');
            }
            if (e.etag != null) {
              xml.writeln('        <d:getetag>${_xmlEscape(e.etag!)}</d:getetag>');
            }
            xml.writeln(
              '        <d:getlastmodified>${HttpDate.format(e.modified)}</d:getlastmodified>',
            );
            if (wantsQuota) {
              xml
                ..writeln('        <d:quota-used-bytes>1048576</d:quota-used-bytes>')
                ..writeln('        <d:quota-available-bytes>9437184</d:quota-available-bytes>');
            }
            xml
              ..writeln('      </d:prop>')
              ..writeln('      <d:status>HTTP/1.1 200 OK</d:status>')
              ..writeln('    </d:propstat>')
              ..writeln('  </d:response>');
          }
          xml.writeln('</d:multistatus>');
          res.statusCode = 207;
          res.headers.contentType = ContentType('application', 'xml', charset: 'utf-8');
          res.write(xml.toString());
          await res.close();
          return;

        case 'MKCOL':
          await req.drain<void>();
          if (nodes.containsKey(panelPath)) {
            res.statusCode = HttpStatus.methodNotAllowed;
            await res.close();
            return;
          }
          final parentIdx = panelPath.lastIndexOf('/');
          final parent = parentIdx <= 0 ? '/' : panelPath.substring(0, parentIdx);
          if (!nodes.containsKey(parent)) {
            res.statusCode = HttpStatus.conflict;
            await res.close();
            return;
          }
          nodes[panelPath] = _MockEntry(isDir: true);
          res.statusCode = HttpStatus.created;
          await res.close();
          return;

        case 'PUT':
          final builder = BytesBuilder(copy: false);
          await for (final chunk in req) {
            builder.add(chunk);
          }
          final parentIdx = panelPath.lastIndexOf('/');
          final parent = parentIdx <= 0 ? '/' : panelPath.substring(0, parentIdx);
          if (!nodes.containsKey(parent)) {
            res.statusCode = HttpStatus.conflict;
            await res.close();
            return;
          }
          final data = builder.takeBytes();
          nodes[panelPath] = _MockEntry(
            isDir: false,
            bytes: data,
            contentType:
                req.headers.contentType?.mimeType ?? 'application/octet-stream',
            etag: '"etag-${data.length}"',
          );
          res.statusCode = HttpStatus.created;
          await res.close();
          return;

        case 'GET':
          await req.drain<void>();
          if (redirectDownloadsTo != null) {
            res.statusCode = HttpStatus.found;
            res.headers.set(HttpHeaders.locationHeader, redirectDownloadsTo!);
            await res.close();
            return;
          }
          final entry = nodes[panelPath];
          if (entry == null || entry.isDir) {
            res.statusCode = HttpStatus.notFound;
            await res.close();
            return;
          }
          final payload = entry.bytes ?? Uint8List(0);
          res.statusCode = HttpStatus.ok;
          res.headers.contentLength = payload.length;
          res.headers.set(HttpHeaders.contentTypeHeader, entry.contentType);
          res.add(payload);
          await res.close();
          return;

        case 'MOVE':
          await req.drain<void>();
          final destHeader = req.headers.value('destination');
          final overwrite = (req.headers.value('overwrite') ?? 'T').toUpperCase();
          if (destHeader == null || !nodes.containsKey(panelPath)) {
            res.statusCode = HttpStatus.notFound;
            await res.close();
            return;
          }
          final destUri = Uri.parse(destHeader);
          final destPath = _panelPathFromUri(destUri);
          if (destPath == null) {
            res.statusCode = HttpStatus.badGateway;
            await res.close();
            return;
          }
          if (nodes.containsKey(destPath) && overwrite == 'F') {
            res.statusCode = HttpStatus.preconditionFailed;
            await res.close();
            return;
          }
          final keys = nodes.keys
              .where((k) => k == panelPath || k.startsWith('$panelPath/'))
              .toList();
          for (final k in keys) {
            final v = nodes.remove(k)!;
            final next = k == panelPath
                ? destPath
                : '$destPath${k.substring(panelPath.length)}';
            nodes[next] = v;
          }
          res.statusCode = HttpStatus.created;
          await res.close();
          return;

        case 'DELETE':
          await req.drain<void>();
          if (!nodes.containsKey(panelPath)) {
            res.statusCode = HttpStatus.notFound;
            await res.close();
            return;
          }
          nodes.removeWhere((k, _) => k == panelPath || k.startsWith('$panelPath/'));
          res.statusCode = HttpStatus.noContent;
          await res.close();
          return;

        default:
          await req.drain<void>();
          res.statusCode = HttpStatus.methodNotAllowed;
          await res.close();
      }
    } catch (_) {
      res.statusCode = HttpStatus.internalServerError;
      await res.close();
    }
  }

  static String _xmlEscape(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ════════════════════════════════════════════════════════════════
  // 1. Domain helpers
  // ════════════════════════════════════════════════════════════════

  group('WebDAV domain helpers', () {
    test('parseWebdavEndpoint handles scheme, mount, trailing slash, default ports', () {
      final p1 = parseWebdavEndpoint('https://dav.jianguoyun.com/dav/');
      expect(p1.scheme, 'https');
      expect(p1.host, 'dav.jianguoyun.com');
      expect(p1.port, isNull);
      expect(p1.mount, '/dav');
      expect(p1.origin, 'https://dav.jianguoyun.com');
      expect(p1.normalizedUrl, 'https://dav.jianguoyun.com/dav');
      expect(p1.displayEndpoint, 'dav.jianguoyun.com/dav');

      final p2 = parseWebdavEndpoint('nas.local:5244/dav/sub/');
      expect(p2.scheme, 'https');
      expect(p2.port, 5244);
      expect(p2.mount, '/dav/sub');
      expect(p2.normalizedUrl, 'https://nas.local:5244/dav/sub');

      final p3 = parseWebdavEndpoint('http://127.0.0.1:80/');
      expect(p3.port, isNull);
      expect(p3.mount, '');
      expect(p3.normalizedUrl, 'http://127.0.0.1');

      expect(() => parseWebdavEndpoint(''), throwsFormatException);
      expect(() => parseWebdavEndpoint('ftp://host/dav'), throwsFormatException);
    });

    test('webdavHomeWithin strips duplicated mount safely without corrupting /dav2', () {
      expect(webdavHomeWithin('/dav', ''), '/');
      expect(webdavHomeWithin('/dav', '/dav'), '/');
      expect(webdavHomeWithin('/dav', '/dav/备份'), '/备份');
      expect(webdavHomeWithin('/dav', '/备份'), '/备份');
      expect(webdavHomeWithin('/dav', '/dav2/file'), '/dav2/file');
      expect(webdavHomeWithin('', '/backups/'), '/backups');
    });

    test('webdavPanelOfHref strips mount on segment boundary and decodes CJK', () {
      expect(
        webdavPanelOfHref('/dav', 'https://other.proxy/dav/%E5%A4%87%E4%BB%BD/a%20b.txt'),
        '/备份/a b.txt',
      );
      expect(webdavPanelOfHref('/dav', '/dav/'), '/');
      expect(webdavPanelOfHref('/dav', '/dav2/x'), '/dav2/x');
    });

    test('webdavAuthLabel matches desktop labels', () {
      expect(webdavAuthLabel(WebdavAuthMode.auto), 'WebDAV');
      expect(webdavAuthLabel(WebdavAuthMode.basic), 'WebDAV (Basic)');
      expect(webdavAuthLabel(WebdavAuthMode.digest), 'WebDAV (Digest)');
    });
  });

  // ════════════════════════════════════════════════════════════════
  // 2. Wire tests against real loopback WebDAV server
  // ════════════════════════════════════════════════════════════════

  group('DartWebdavApi & DartTransfersApi wire tests (webdav_client_plus)', () {
    late Directory tempDir;
    HttpOverrides? prevOverrides;

    setUp(() async {
      prevOverrides = HttpOverrides.current;
      HttpOverrides.global = _AllowLoopbackHttpOverrides();
      DartWebdavApi.clearAuthCache();
      tempDir = await Directory.systemTemp.createTemp('webdav_wire_test_');
    });

    tearDown(() async {
      HttpOverrides.global = prevOverrides;
      DartWebdavApi.clearAuthCache();
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } on FileSystemException {
        // best-effort
      }
    });

    test('Basic Auth full workflow on /dav mount: list, CJK/#, stat, mkdir, rename, delete, quota', () async {
      final server = _MockWebdavServer(
        mount: '/dav',
        authKind: _MockAuthKind.basic,
      );
      await server.start();
      addTearDown(server.close);

      server.nodes['/资料'] = _MockEntry(isDir: true);
      server.nodes['/资料/报告 #1.txt'] = _MockEntry(
        isDir: false,
        bytes: Uint8List.fromList(utf8.encode('hello webdav')),
        contentType: 'text/plain',
        etag: '"e1"',
      );

      final host = HostRow(
        id: 'wd-basic',
        name: 'Mounted Basic',
        user: 'alice',
        password: 's3cr3t',
        hostname: '${server.endpointUrl}/',
        port: 0,
        kind: 'webdav',
        webdavSettings: const WebdavSettings(
          auth: WebdavAuthMode.basic,
          root: '/dav/资料',
        ),
      );

      const api = DartWebdavApi();

      // Test connection auto-strips duplicated /dav prefix from root
      final testRes = await api.testConnection(host);
      expect(testRes.homePath, '/资料');
      expect(testRes.itemCount, 1);
      expect(testRes.detectedAuth, WebdavAuthMode.basic);

      // List CJK folder containing space & '#'
      final entries = await api.list(host, '/资料');
      expect(entries, hasLength(1));
      expect(entries.first.name, '报告 #1.txt');
      expect(entries.first.path, '/资料/报告 #1.txt');
      expect(entries.first.size, 12);
      expect(entries.first.etag, '"e1"');

      // Stat & exists
      final st = await api.stat(host, '/资料/报告 #1.txt');
      expect(st.contentType, 'text/plain');
      expect(await api.exists(host, '/资料/报告 #1.txt'), isTrue);
      expect(await api.exists(host, '/资料/missing.txt'), isFalse);

      // Create dir + duplicate guard
      await api.createDir(host, '/资料/新建目录');
      expect(server.nodes.containsKey('/资料/新建目录'), isTrue);
      await expectLater(
        () => api.createDir(host, '/资料/新建目录'),
        throwsA(isA<EngineException>()),
      );

      // Rename file & dir (with overwrite protection)
      await api.rename(host, '/资料/报告 #1.txt', '/资料/新报告.txt');
      expect(server.nodes.containsKey('/资料/新报告.txt'), isTrue);
      expect(server.nodes.containsKey('/资料/报告 #1.txt'), isFalse);

      await api.rename(host, '/资料/新建目录', '/资料/归档目录', isDir: true);
      expect(server.nodes.containsKey('/资料/归档目录'), isTrue);

      // Quota (RFC 4331)
      final quota = await api.readQuota(host, '/');
      expect(quota, isNotNull);
      expect(quota!.usedBytes, 1048576);
      expect(quota.availableBytes, 9437184);

      // Remove file and recursive dir
      await api.remove(
        host,
        const WebdavEntry(
          name: '新报告.txt',
          path: '/资料/新报告.txt',
          kind: WebdavEntryKind.file,
        ),
      );
      expect(server.nodes.containsKey('/资料/新报告.txt'), isFalse);

      await api.remove(
        host,
        const WebdavEntry(
          name: '资料',
          path: '/资料',
          kind: WebdavEntryKind.dir,
        ),
      );
      expect(server.nodes.containsKey('/资料'), isFalse);
      expect(server.nodes.containsKey('/资料/归档目录'), isFalse);
    });

    test('Auto mode negotiates RFC 7616 Digest Auth without leaking Basic & supports streamed upload/download', () async {
      final server = _MockWebdavServer(
        mount: '/webdav',
        authKind: _MockAuthKind.digest,
      );
      await server.start();
      addTearDown(server.close);

      server.nodes['/notes.txt'] = _MockEntry(
        isDir: false,
        bytes: Uint8List.fromList(utf8.encode('digest payload')),
        contentType: 'text/plain',
      );

      final host = HostRow(
        id: 'wd-digest',
        name: 'Digest NAS',
        user: 'alice',
        password: 's3cr3t',
        hostname: server.endpointUrl,
        port: 0,
        kind: 'webdav',
        webdavSettings: const WebdavSettings(auth: WebdavAuthMode.auto),
      );

      const api = DartWebdavApi();
      final res = await api.testConnection(host);
      expect(res.detectedAuth, WebdavAuthMode.digest);
      expect(res.itemCount, 1);
      // Auto mode probed OPTIONS unauthenticated and went straight to Digest
      expect(server.sawBasicHeader, isFalse);

      // Streamed upload & download via DartTransfersApi under Digest auth
      final db = DatabaseService.openInMemory();
      addTearDown(db.close);
      final transfers = DartTransfersApi(
        DartSshApi(db),
        stagingDir: () async => tempDir,
      );
      addTearDown(transfers.dispose);

      // Clear cache to also verify explicit Digest nonce priming before streamed PUT
      DartWebdavApi.clearAuthCache();
      final digestExplicitHost = host.copyWith(
        webdavSettings: const WebdavSettings(auth: WebdavAuthMode.digest),
      );
      final uploadBytes = Uint8List.fromList(
        List<int>.generate(65536, (i) => i % 251),
      );
      final upDone = Completer<TransferProgress>();
      final sub = transfers.onProgress.listen((p) {
        if (p.protocol == TransferProtocol.webdav &&
            p.direction == TransferDirection.up &&
            (p.state == TransferState.done || p.state == TransferState.failed)) {
          if (!upDone.isCompleted) upDone.complete(p);
        }
      });

      final upId = await transfers.webdavUpload(
        digestExplicitHost,
        '/uploaded.bin',
        uploadBytes.length,
        Stream.fromIterable([
          uploadBytes.sublist(0, 32768),
          uploadBytes.sublist(32768),
        ]),
      );
      final upRes = await upDone.future.timeout(const Duration(seconds: 10));
      await sub.cancel();
      expect(upRes.id, upId);
      expect(upRes.state, TransferState.done);
      expect(server.nodes['/uploaded.bin']?.bytes, uploadBytes);

      // Streamed download back to disk
      final localFile = File('${tempDir.path}/downloaded.bin');
      final dlDone = Completer<TransferProgress>();
      final sub2 = transfers.onProgress.listen((p) {
        if (p.protocol == TransferProtocol.webdav &&
            p.direction == TransferDirection.down &&
            (p.state == TransferState.done || p.state == TransferState.failed)) {
          if (!dlDone.isCompleted) dlDone.complete(p);
        }
      });

      await transfers.webdavDownload(
        digestExplicitHost,
        '/uploaded.bin',
        localFile.path,
        totalSize: uploadBytes.length,
      );
      final dlRes = await dlDone.future.timeout(const Duration(seconds: 10));
      await sub2.cancel();
      expect(dlRes.state, TransferState.done);
      expect(await localFile.readAsBytes(), uploadBytes);
      expect(server.sawBasicHeader, isFalse);
    });

    test('Auto mode falls back to Digest when OPTIONS succeeds unauthenticated (Apache/Nginx pattern)', () async {
      final server = _MockWebdavServer(
        mount: '/dav',
        authKind: _MockAuthKind.digest,
        allowOptionsWithoutAuth: true,
      );
      await server.start();
      addTearDown(server.close);
      server.nodes['/hello.txt'] = _MockEntry(
        isDir: false,
        bytes: Uint8List.fromList(utf8.encode('hi')),
      );

      final host = HostRow(
        id: 'wd-digest-fallback',
        name: 'Apache Digest',
        user: 'alice',
        password: 's3cr3t',
        hostname: server.endpointUrl,
        port: 0,
        kind: 'webdav',
        webdavSettings: const WebdavSettings(auth: WebdavAuthMode.auto),
      );

      const api = DartWebdavApi();
      final res = await api.testConnection(host);
      expect(res.detectedAuth, WebdavAuthMode.digest);
      expect(res.itemCount, 1);

      final items = await api.list(host, '/');
      expect(items.map((e) => e.name).toList(), ['hello.txt']);
    });

    test('Cross-origin 302 download redirect strips credentials and streams bytes to disk', () async {
      final payload = Uint8List.fromList(List<int>.generate(4096, (i) => (i * 7) % 256));
      String? cdnAuth;

      final cdn = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => cdn.close(force: true));
      cdn.listen((req) async {
        cdnAuth = req.headers.value(HttpHeaders.authorizationHeader);
        req.response
          ..statusCode = HttpStatus.ok
          ..headers.contentLength = payload.length
          ..add(payload);
        await req.response.close();
      });

      final server = _MockWebdavServer(
        mount: '/dav',
        authKind: _MockAuthKind.basic,
        redirectDownloadsTo: 'http://127.0.0.1:${cdn.port}/cdn/direct.bin',
      );
      await server.start();
      addTearDown(server.close);
      server.nodes['/direct.bin'] = _MockEntry(isDir: false, bytes: payload);

      final host = HostRow(
        id: 'wd-302',
        name: 'Alist Gateway',
        user: 'alice',
        password: 's3cr3t',
        hostname: server.endpointUrl,
        port: 0,
        kind: 'webdav',
        webdavSettings: const WebdavSettings(auth: WebdavAuthMode.basic),
      );

      final db = DatabaseService.openInMemory();
      addTearDown(db.close);
      final transfers = DartTransfersApi(
        DartSshApi(db),
        stagingDir: () async => tempDir,
      );
      addTearDown(transfers.dispose);

      final localFile = File('${tempDir.path}/direct.bin');
      final done = Completer<TransferProgress>();
      final sub = transfers.onProgress.listen((p) {
        if (p.state == TransferState.done || p.state == TransferState.failed) {
          if (!done.isCompleted) done.complete(p);
        }
      });

      await transfers.webdavDownload(
        host,
        '/direct.bin',
        localFile.path,
        totalSize: payload.length,
      );
      final res = await done.future.timeout(const Duration(seconds: 10));
      await sub.cancel();

      expect(res.state, TransferState.done);
      expect(await localFile.readAsBytes(), payload);
      expect(cdnAuth, isNull);
    });

    test('Anonymous public WebDAV and 401/404 error formatting', () async {
      final publicServer = _MockWebdavServer(
        mount: '',
        authKind: _MockAuthKind.none,
      );
      await publicServer.start();
      addTearDown(publicServer.close);
      publicServer.nodes['/public.txt'] = _MockEntry(
        isDir: false,
        bytes: Uint8List.fromList(utf8.encode('open')),
      );

      final anonHost = HostRow(
        id: 'wd-anon',
        name: 'Public DAV',
        user: '',
        password: '',
        hostname: publicServer.endpointUrl,
        port: 0,
        kind: 'webdav',
      );

      const api = DartWebdavApi();
      final res = await api.testConnection(anonHost);
      expect(res.anonymous, isTrue);
      expect(res.itemCount, 1);

      await expectLater(
        () => api.stat(anonHost, '/does-not-exist'),
        throwsA(
          isA<EngineException>().having((e) => e.message, 'msg', contains('404')),
        ),
      );
    });
  });

  // ════════════════════════════════════════════════════════════════
  // 3. SQLite persistence, SessionsController & UI integration tests
  // ════════════════════════════════════════════════════════════════

  group('WebDAV SQLite, Sessions & UI integration', () {
    late Directory tempDir;
    late DartEngineApi native;

    setUp(() async {
      await initializeDateFormatting('zh_CN');
      SharedPreferences.setMockInitialValues({});
      tempDir = await Directory.systemTemp.createTemp('webdav_ui_test_');
      native = DartEngineApi.forTest(dbPath: '${tempDir.path}/test.db');
      Engine.register(native);
      Get.testMode = true;
    });

    tearDown(() async {
      Get.reset();
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } on FileSystemException {
        // best-effort
      }
    });

    void useCompact(WidgetTester tester) {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    Future<void> initControllers() async {
      final settings = Get.put(SettingsController());
      await settings.load();
      final hosts = Get.put(HostsController());
      await hosts.load();
      Get.put(SessionsController());
      Get.put(TransfersController());
      Get.put(DownloadsController(store: MemoryFileStore()));
      Get.put(ShellController());
    }

    test('HostRow SQLite CRUD persists webdavSettings accurately', () async {
      final created = await native.hosts.create(
        const HostRow(
          id: '',
          name: 'Synology DAV',
          user: 'admin',
          password: 'pw',
          hostname: 'https://nas.lan:5006/dav',
          port: 0,
          kind: 'webdav',
          webdavSettings: WebdavSettings(
            auth: WebdavAuthMode.digest,
            root: '/documents',
            allowInvalidCerts: true,
          ),
        ),
      );

      final loaded = (await native.hosts.list()).firstWhere(
        (h) => h.id == created.id,
      );
      expect(loaded.isWebdav, isTrue);
      expect(loaded.isSupported, isTrue);
      expect(loaded.webdavSettings.auth, WebdavAuthMode.digest);
      expect(loaded.webdavSettings.root, '/documents');
      expect(loaded.webdavSettings.allowInvalidCerts, isTrue);

      await native.hosts.update(
        loaded.copyWith(
          webdavSettings: const WebdavSettings(
            auth: WebdavAuthMode.basic,
            root: '/backups',
            allowInvalidCerts: false,
          ),
        ),
      );
      final updated = (await native.hosts.list()).firstWhere(
        (h) => h.id == created.id,
      );
      expect(updated.webdavSettings.auth, WebdavAuthMode.basic);
      expect(updated.webdavSettings.root, '/backups');
      expect(updated.webdavSettings.allowInvalidCerts, isFalse);
    });

    testWidgets('Create WebDAV host via HostEditPage form & test connection', (
      tester,
    ) async {
      useCompact(tester);
      await tester.pumpWidget(const WinSshApp());
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('Add your first host'));
      await tester.pumpAndSettle();

      // Switch to WebDAV
      await tester.tap(find.text('WebDAV'));
      await tester.pumpAndSettle();

      // Enter endpoint & root
      await tester.enterText(
        find.widgetWithText(TextField, 'https://dav.example.com/dav/'),
        'https://dav.jianguoyun.com/dav/',
      );
      await tester.enterText(
        find.widgetWithText(TextField, '/backups (empty = endpoint root)'),
        '/documents',
      );
      await tester.tap(find.text('Digest'));
      await tester.pumpAndSettle();

      // Scroll to Test connection and run it
      await tester.drag(find.byType(ListView).last, const Offset(0, -450));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Test connection'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Connected'), findsOneWidget);

      // Save host
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 2500));

      final hosts = Get.find<HostsController>().hosts;
      expect(hosts, hasLength(1));
      expect(hosts.first.isWebdav, isTrue);
      expect(hosts.first.hostname, 'https://dav.jianguoyun.com/dav/');
      expect(hosts.first.webdavSettings.auth, WebdavAuthMode.digest);
      expect(hosts.first.webdavSettings.root, '/documents');
    });

    testWidgets('WebdavPage + SessionsPage + HostBrowser persistent deep-path session & tablet detail sheet', (
      tester,
    ) async {
      useCompact(tester);
      await native.hosts.create(
        const HostRow(
          id: 'wd-1',
          name: 'Nextcloud DAV',
          user: 'alice',
          password: 'pw',
          hostname: 'https://cloud.example.com/remote.php/dav/files/alice',
          port: 0,
          kind: 'webdav',
          webdavSettings: WebdavSettings(auth: WebdavAuthMode.auto),
        ),
      );
      await initControllers();
      final shell = Get.find<ShellController>();
      final sessions = Get.find<SessionsController>();

      Widget buildHostNav() => Navigator(
        key: Get.nestedKey(NavIds.hosts),
        initialRoute: Routes.hosts,
        onGenerateRoute: (settings) {
          final Widget page = switch (settings.name) {
            Routes.webdav => const WebdavPage(),
            Routes.sessions => const SessionsPage(),
            _ => const Scaffold(body: SafeArea(child: HostBrowser())),
          };
          return GetPageRoute(settings: settings, page: () => page);
        },
      );

      await tester.pumpWidget(
        GetMaterialApp(
          translations: AppTranslations(),
          locale: const Locale('zh', 'CN'),
          fallbackLocale: const Locale('zh', 'CN'),
          theme: buildAppTheme(Brightness.light, style: VisualStyle.classic),
          home: buildHostNav(),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Tap WebDAV host -> enters browser and drills down /documents/reports
      await tester.tap(find.text('Nextcloud DAV'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('documents/'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('reports/'));
      await tester.pumpAndSettle();

      expect(find.text('q4-summary.md'), findsOneWidget);
      expect(find.text('archive.zip'), findsOneWidget);
      expect(sessions.activeCount, 1);

      // 2. Open file details sheet
      await tester.tap(find.text('q4-summary.md'));
      await tester.pumpAndSettle();
      expect(find.text('/documents/reports/q4-summary.md'), findsOneWidget);
      expect(find.text('下载'), findsOneWidget);
      expect(find.text('重命名'), findsOneWidget);
      expect(find.text('删除'), findsOneWidget);
      Navigator.of(tester.element(find.text('下载'))).pop();
      await tester.pumpAndSettle();

      // 3. Back to Hosts -> active session strip shows DAV /documents/reports
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();
      expect(find.text('运行中会话'), findsOneWidget);
      expect(find.textContaining('/documents/reports'), findsOneWidget);

      // 4. SessionsPage shows WebDAV session card & resumes exact path on tap
      shell.push(Routes.sessions);
      await tester.pumpAndSettle();
      expect(find.text('Nextcloud DAV'), findsOneWidget);
      expect(find.text('/documents/reports'), findsOneWidget);
      expect(find.byTooltip('打开 SFTP'), findsNothing);
      expect(find.byTooltip('断开'), findsNothing);

      await tester.tap(find.text('/documents/reports'));
      await tester.pumpAndSettle();
      expect(find.text('q4-summary.md'), findsOneWidget);

      // 5. Return & close WebDAV session
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('关闭会话'));
      await tester.pumpAndSettle();
      expect(sessions.entries, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('WebdavPage renders cleanly on tablet across Classic, Glass, and MIUIX', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1264, 681);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await native.hosts.create(
        const HostRow(
          id: 'wd-tab',
          name: 'Tablet DAV',
          user: 'u',
          password: 'p',
          hostname: 'https://dav.example.com/dav',
          port: 0,
          kind: 'webdav',
        ),
      );
      await initControllers();

      for (final style in [
        VisualStyle.classic,
        VisualStyle.glass,
        VisualStyle.miuix,
      ]) {
        await tester.pumpWidget(
          LiquidGlassWidgets.wrap(
            theme: buildGlassTheme(),
            child: GetMaterialApp(
              key: ValueKey('app-${style.name}'),
              translations: AppTranslations(),
              locale: const Locale('zh', 'CN'),
              fallbackLocale: const Locale('zh', 'CN'),
              theme: buildAppTheme(Brightness.light, style: style),
              builder: (_, child) =>
                  MiuixThemeBridge(child: child ?? const SizedBox.shrink()),
              initialRoute: Routes.webdav,
              onGenerateRoute: (_) => GetPageRoute(
                settings: const RouteSettings(
                  name: Routes.webdav,
                  arguments: 'wd-tab',
                ),
                page: () => const WebdavPage(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Tablet DAV'), findsOneWidget);
        expect(find.text('README.txt'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  });
}

class _AllowLoopbackHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context);
  }
}
