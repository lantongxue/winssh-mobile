import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:winssh/engine/webdav_store.dart';

/// 远端副本名（与真实备份同名，走一遍 `_filePath` 拼接）。
const _name = 'winssh_backup_20261127_120000.wspbak';

void main() {
  final payload = Uint8List.fromList(List<int>.generate(1024, (i) => i % 256));

  test('下载跟随跨域 302 直链，且不把 Basic 凭据带到目标域', () async {
    String? cdnAuth;
    String? originAuth;

    // 目标域：直链服务，不需要凭据。
    final cdn = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    cdn.listen((request) async {
      cdnAuth = request.headers.value(HttpHeaders.authorizationHeader);
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.binary
        ..add(payload);
      await request.response.close();
    });

    // 源域：WebDAV 网关，GET 一律 302 到直链。
    final origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    origin.listen((request) async {
      originAuth = request.headers.value(HttpHeaders.authorizationHeader);
      request.response
        ..statusCode = HttpStatus.found
        ..headers.set(
          HttpHeaders.locationHeader,
          'http://127.0.0.1:${cdn.port}/direct/$_name',
        );
      await request.response.close();
    });

    final store = WebdavStore(
      endpoint: 'http://127.0.0.1:${origin.port}',
      root: 'winssh_backups',
      username: 'user',
      password: 'secret',
    );
    try {
      final bytes = await store.read(_name);
      expect(bytes, payload);
      expect(originAuth, startsWith('Basic '));
      expect(cdnAuth, isNull);
    } finally {
      store.close();
      await origin.close(force: true);
      await cdn.close(force: true);
    }
  });
}
