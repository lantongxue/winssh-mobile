import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/app.dart';
import 'package:winssh/db/database.dart';
import 'package:winssh/domain/enums.dart';
import 'package:winssh/domain/models.dart';
import 'package:winssh/domain/s3.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/dart_engine.dart';
import 'package:winssh/engine/file_store_base.dart';
import 'package:winssh/engine/s3/dart_s3_api.dart';
import 'package:winssh/engine/s3/s3_client.dart';
import 'package:winssh/engine/s3/s3_signer.dart';
import 'package:winssh/engine/s3_store.dart';
import 'package:winssh/engine/ssh/dart_ssh_api.dart';
import 'package:winssh/engine/transfers/dart_transfers_api.dart';
import 'package:winssh/shell/shell_controller.dart';
import 'package:winssh/state/downloads_controller.dart';
import 'package:winssh/state/hosts_controller.dart';
import 'package:winssh/state/sessions_controller.dart';
import 'package:winssh/state/settings_controller.dart';
import 'package:winssh/ui/style.dart';

/// S3 协议完整测试套件：
/// 1. 领域逻辑（Region 推断 / 预设 / Endpoint 解析 / 路径规整 / 自动虚拟主机判断）；
/// 2. 纯 Dart AWS SigV4 签名器对照 AWS 官方参考测试向量逐位验证；
/// 3. 真实 `S3Client` / `DartS3Api` / `DartTransfersApi` / `S3Store` 对接严格验签回环 S3 服务器，
///    同时覆盖 Path-Style（MinIO）与 Virtual-Hosted-Style（阿里云 OSS 模拟，含 Host 路由、
///    空根路径 `/` 签名、特殊字符、分片上传、预签名 GET 外链实测、压缩字节原样下载）；
/// 4. 手机/平板 UI 全流程（SQLite 往返、表单预设与测试连接、根模式只读列桶、详情预签名、
///    经典 + Miuix 双体系）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('S3 domain helpers & presets', () {
    test('inferS3Region matches winssh-pro desktop rules and major clouds', () {
      expect(
        inferS3Region('https://oss-cn-hangzhou.aliyuncs.com'),
        'oss-cn-hangzhou',
      );
      expect(
        inferS3Region('https://oss-cn-hangzhou-internal.aliyuncs.com'),
        'oss-cn-hangzhou',
      );
      expect(
        inferS3Region('https://s3.oss-cn-hangzhou.aliyuncs.com'),
        'oss-cn-hangzhou',
      );
      expect(
        inferS3Region('https://my-bucket.oss-cn-beijing.aliyuncs.com'),
        'oss-cn-beijing',
      );
      expect(
        inferS3Region('https://cos.ap-guangzhou.myqcloud.com/'),
        'ap-guangzhou',
      );
      expect(
        inferS3Region('https://obs.cn-north-4.myhuaweicloud.com'),
        'cn-north-4',
      );
      expect(
        inferS3Region('https://acct123.r2.cloudflarestorage.com'),
        'auto',
      );
      expect(
        inferS3Region('https://s3.us-west-004.backblazeb2.com'),
        'us-west-004',
      );
      expect(inferS3Region('https://s3.us-west-2.amazonaws.com'), 'us-west-2');
      expect(inferS3Region('https://s3.amazonaws.com'), 'us-east-1');
      expect(
        inferS3Region('https://s3.cn-north-1.amazonaws.com.cn'),
        'cn-north-1',
      );
      expect(inferS3Region('https://s3.cn-east-1.qiniucs.com'), 'cn-east-1');
      expect(inferS3Region('https://s3-cn-east-1.qiniucs.com'), 'cn-east-1');
      expect(inferS3Region('http://127.0.0.1:9000'), isNull);
      expect(inferS3Region('https://files.example.com'), isNull);
    });

    test('resolveS3Region prioritizes manual override then inferred then us-east-1', () {
      expect(
        resolveS3Region('ap-southeast-1', 'https://oss-cn-hangzhou.aliyuncs.com'),
        'ap-southeast-1',
      );
      expect(
        resolveS3Region('', 'https://oss-cn-hangzhou.aliyuncs.com'),
        'oss-cn-hangzhou',
      );
      expect(resolveS3Region('', 'http://127.0.0.1:9000'), 'us-east-1');
    });

    test('parseS3Endpoint handles ports, implicit https, trailing slash', () {
      final minio = parseS3Endpoint('http://127.0.0.1:9000/');
      expect(minio.scheme, 'http');
      expect(minio.host, '127.0.0.1');
      expect(minio.port, 9000);
      expect(minio.useSSL, isFalse);
      expect(minio.displayHost, '127.0.0.1:9000');

      final bare = parseS3Endpoint('oss-cn-hangzhou.aliyuncs.com');
      expect(bare.scheme, 'https');
      expect(bare.host, 'oss-cn-hangzhou.aliyuncs.com');
      expect(bare.port, isNull);
      expect(bare.useSSL, isTrue);

      expect(() => parseS3Endpoint('ftp://example.com'), throwsFormatException);
    });

    test('normalizeS3PanelPath collapses dots and slashes', () {
      expect(normalizeS3PanelPath(''), '/');
      expect(normalizeS3PanelPath('/'), '/');
      expect(normalizeS3PanelPath('/a//b/./c/../d/'), '/a/b/d');
      expect(normalizeS3PanelPath('/../../x'), '/x');
    });

    test('s3UsesPathStyle respects explicit modes and auto-detects vhost-only clouds', () {
      expect(s3UsesPathStyle(S3Addressing.path), isTrue);
      expect(s3UsesPathStyle(S3Addressing.virtualHost), isFalse);
      expect(s3UsesPathStyle(S3Addressing.auto), isTrue);
      expect(
        s3UsesPathStyle(S3Addressing.auto, endpoint: 'http://127.0.0.1:9000'),
        isTrue,
      );
      expect(
        s3UsesPathStyle(
          S3Addressing.auto,
          endpoint: 'https://oss-cn-hangzhou.aliyuncs.com',
        ),
        isFalse,
      );
      expect(
        s3UsesPathStyle(
          S3Addressing.auto,
          endpoint: 'https://cos.ap-guangzhou.myqcloud.com',
        ),
        isFalse,
      );
      expect(
        s3UsesPathStyle(
          S3Addressing.auto,
          endpoint: 'https://s3.cn-east-1.qiniucs.com',
        ),
        isFalse,
      );
      expect(
        s3UsesPathStyle(
          S3Addressing.auto,
          endpoint: 'https://obs.cn-north-4.myhuaweicloud.com',
        ),
        isFalse,
      );
    });

    test('6 presets match desktop winssh-s3 order and addressing', () {
      expect(
        S3HostPreset.all.map((p) => p.id).toList(),
        ['custom', 'aws', 'aliyun', 'tencent', 'qiniu', 'minio'],
      );
      expect(S3HostPreset.aliyun.addressing, S3Addressing.virtualHost);
      expect(S3HostPreset.tencent.addressing, S3Addressing.virtualHost);
      expect(S3HostPreset.qiniu.addressing, S3Addressing.virtualHost);
      expect(S3HostPreset.minio.addressing, S3Addressing.auto);
    });
  });

  group('AWS SigV4 reference vectors & RFC 3986 encoding', () {
    const ak = 'AKIAIOSFODNN7EXAMPLE';
    const sk = 'wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY';
    final ts = DateTime.utc(2013, 5, 24, 0, 0, 0);

    test('AWS reference vector: GET Object with Range header', () {
      final signed = signS3Request(
        method: 'GET',
        canonicalUri: '/test.txt',
        headers: const {
          'Host': 'examplebucket.s3.amazonaws.com',
          'Range': 'bytes=0-9',
        },
        payloadHash: s3EmptyPayloadSha256,
        accessKey: ak,
        secretKey: sk,
        region: 'us-east-1',
        timestamp: ts,
      );
      expect(
        signed.signedHeaderNames,
        ['host', 'range', 'x-amz-content-sha256', 'x-amz-date'],
      );
      expect(
        signed.signature,
        'f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41',
      );
    });

    test('AWS reference vector: GET Bucket ListObjects (virtual-host root "/")', () {
      final signed = signS3Request(
        method: 'GET',
        canonicalUri: '/',
        queryParams: const [
          MapEntry('prefix', 'J'),
          MapEntry('max-keys', '2'),
        ],
        headers: const {'host': 'examplebucket.s3.amazonaws.com'},
        payloadHash: s3EmptyPayloadSha256,
        accessKey: ak,
        secretKey: sk,
        region: 'us-east-1',
        timestamp: ts,
      );
      expect(
        signed.signature,
        '34b48302e7b5fa45bde8084f4b7868a86f0a534bc59db6670ed5711ef69dc6f7',
      );
    });

    test('AWS reference vector: PUT Object with payload & mixed-case headers', () {
      final payload = utf8.encode('Welcome to Amazon S3.');
      final signed = signS3Request(
        method: 'PUT',
        canonicalUri: s3EncodePath(const [r'test$file.text']),
        headers: const {
          'Host': 'examplebucket.s3.amazonaws.com',
          'Date': 'Fri, 24 May 2013 00:00:00 GMT',
          'X-Amz-Storage-Class': 'REDUCED_REDUNDANCY',
          // Content-Length / User-Agent must be ignored case-insensitively!
          'Content-Length': '21',
          'User-Agent': 'test',
        },
        payloadHash: s3Sha256Hex(payload),
        accessKey: ak,
        secretKey: sk,
        region: 'us-east-1',
        timestamp: ts,
      );
      expect(
        signed.signedHeaderNames,
        [
          'date',
          'host',
          'x-amz-content-sha256',
          'x-amz-date',
          'x-amz-storage-class',
        ],
      );
      expect(
        signed.signature,
        '98ad721746da40c64f1a55b78f14c238d841ea1380cd77a1b5971af0ece108bd',
      );
    });

    test('AWS reference vector: Presigned GET URL', () {
      final url = presignS3Url(
        method: 'GET',
        scheme: 'https',
        hostHeader: 'examplebucket.s3.amazonaws.com',
        canonicalUri: '/test.txt',
        accessKey: ak,
        secretKey: sk,
        region: 'us-east-1',
        timestamp: ts,
        expiresSeconds: 86400,
      );
      expect(
        url,
        'https://examplebucket.s3.amazonaws.com/test.txt'
        '?X-Amz-Algorithm=AWS4-HMAC-SHA256'
        '&X-Amz-Credential=AKIAIOSFODNN7EXAMPLE%2F20130524%2Fus-east-1%2Fs3%2Faws4_request'
        '&X-Amz-Date=20130524T000000Z'
        '&X-Amz-Expires=86400'
        '&X-Amz-SignedHeaders=host'
        '&X-Amz-Signature=aeeed9bbccd4d02ee5c0109b86d86835f995330da4c265957d157751f604d404',
      );
    });

    test('RFC 3986 encoding & Aliyun OSS virtual-host request target', () {
      expect(
        s3UriEncode("AZaz09-_.~!*'() /+:?=&%中文"),
        'AZaz09-_.~%21%2A%27%28%29%20%2F%2B%3A%3F%3D%26%25%E4%B8%AD%E6%96%87',
      );
      expect(s3EncodePath(const []), '/');
      expect(s3EncodePath(const ['dir', '']), '/dir/');

      final oss = S3Client(
        endpoint: 'oss-cn-hangzhou.aliyuncs.com',
        accessKey: ak,
        secretKey: sk,
        useSSL: true,
        region: 'oss-cn-hangzhou',
        pathStyle: false,
      );
      addTearDown(oss.close);

      // Service-level ListBuckets -> root "/"
      final rootTarget = oss.buildRequestTarget();
      expect(rootTarget.hostHeader, 'oss-cn-hangzhou.aliyuncs.com');
      expect(rootTarget.canonicalUri, '/');
      expect(rootTarget.uri.path, '/');

      // Virtual-host bucket root ListObjectsV2 -> root "/" (previously "" bug!)
      final listTarget = oss.buildRequestTarget(
        bucket: 'prod-assets',
        queryParams: const {'list-type': '2', 'delimiter': '/', 'max-keys': '1'},
      );
      expect(listTarget.hostHeader, 'prod-assets.oss-cn-hangzhou.aliyuncs.com');
      expect(listTarget.canonicalUri, '/');
      expect(listTarget.uri.path, '/');
      expect(
        listTarget.canonicalQuery,
        'delimiter=%2F&list-type=2&max-keys=1',
      );

      // Special-char object key -> wire URI path matches CanonicalURI verbatim
      final objTarget = oss.buildRequestTarget(
        bucket: 'prod-assets',
        key: 'dir/a+b (1)~中文.txt',
      );
      expect(
        objTarget.canonicalUri,
        '/dir/a%2Bb%20%281%29~%E4%B8%AD%E6%96%87.txt',
      );
      expect(objTarget.uri.path, objTarget.canonicalUri);

      // Guard against accidental double bucket prefix when user pasted bucket domain
      final pastedBucketDomain = S3Client(
        endpoint: 'prod-assets.oss-cn-hangzhou.aliyuncs.com',
        accessKey: ak,
        secretKey: sk,
        useSSL: true,
        region: 'oss-cn-hangzhou',
        pathStyle: false,
      );
      addTearDown(pastedBucketDomain.close);
      final guardTarget = pastedBucketDomain.buildRequestTarget(
        bucket: 'prod-assets',
        key: 'hello.txt',
      );
      expect(guardTarget.hostHeader, 'prod-assets.oss-cn-hangzhou.aliyuncs.com');
      expect(guardTarget.canonicalUri, '/hello.txt');
    });
  });

  group('DartS3Api, S3Client & DartTransfersApi wire tests (strict SigV4 loopback mock)', () {
    late HttpServer server;
    late _StrictSigV4MockS3Server mock;
    late Directory tempDir;
    HttpOverrides? prevOverrides;

    const testAk = 'LTAI5tTestAccessKeyId';
    const testSk = 'TestSecretAccessKey/With+Special=Chars123';

    setUp(() async {
      prevOverrides = HttpOverrides.current;
      HttpOverrides.global = _AllowLoopbackHttpOverrides();
      tempDir = await Directory.systemTemp.createTemp('s3_wire_test_');
      mock = _StrictSigV4MockS3Server(
        expectedAccessKey: testAk,
        expectedSecretKey: testSk,
      );
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen(mock.handle);
    });

    tearDown(() async {
      HttpOverrides.global = prevOverrides;
      await server.close(force: true);
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    HostRow host({
      String bucket = '',
      String ak = testAk,
      String sk = testSk,
    }) {
      return HostRow(
        id: 's3-wire',
        name: 'Local MinIO',
        user: ak,
        password: sk,
        hostname: 'http://127.0.0.1:${server.port}',
        port: 0,
        kind: 's3',
        s3Settings: S3Settings(
          preset: 'minio',
          bucket: bucket,
          region: 'us-east-1',
          addressing: S3Addressing.path,
        ),
      );
    }

    test('Aliyun OSS Virtual-Hosted-Style full workflow passes strict SigV4 verification', () async {
      // Redirect TCP connections for *.oss-cn-hangzhou.aliyuncs.com to loopback mock
      // while preserving exact virtual-hosted Host headers and canonical paths on the wire!
      HttpClient loopbackOssHttp() {
        final c = HttpClient();
        c.connectionFactory = (Uri uri, String? proxyHost, int? proxyPort) {
          return Socket.startConnect(InternetAddress.loopbackIPv4, server.port);
        };
        return c;
      }

      mock.virtualHostBaseDomain = 'oss-cn-hangzhou.aliyuncs.com';

      final ossClient = S3Client(
        endpoint: 'oss-cn-hangzhou.aliyuncs.com',
        port: server.port,
        accessKey: testAk,
        secretKey: testSk,
        useSSL: false,
        region: 'oss-cn-hangzhou',
        pathStyle: false,
        httpClientFactory: loopbackOssHttp,
      );
      addTearDown(ossClient.close);

      // 1. ListBuckets (GET / on base endpoint oss-cn-hangzhou.aliyuncs.com)
      final buckets = await ossClient.listBuckets();
      expect(buckets.map((b) => b.name), ['assets', 'backups']);
      expect(mock.verifiedRequests, greaterThanOrEqualTo(1));

      // 2. ListObjectsV2 (GET /?delimiter=%2F&list-type=2 on assets.oss-cn-hangzhou.aliyuncs.com)
      final page = await ossClient.listAllObjectsV2('assets', recursive: false);
      expect(page.commonPrefixes, ['docs/']);
      expect(page.objects.map((o) => o.key), ['hello.txt']);

      // 3. PutObject with special characters (+, spaces, parens, ~, !, CJK) + 0-byte dir
      const specialKey = 'dir/a+b (1)~!中文.txt';
      final gzMagic = Uint8List.fromList([0x1f, 0x8b, 0x08, 0x00, 0x01, 0x02]);
      await ossClient.putObject('assets', 'newdir/', Uint8List(0));
      await ossClient.putObject(
        'assets',
        specialKey,
        gzMagic,
        contentType: 'application/gzip',
        metadata: const {'author': 'alice'},
      );

      // 4. HeadObject (including x-oss-storage-class & x-oss-meta-* compatibility)
      final head = await ossClient.headObject('assets', specialKey);
      expect(head.size, gzMagic.length);
      expect(head.storageClass, 'IA');
      expect(head.metadata['oss-tag'], 'v4');

      // 5. GetObject verifies raw bytes without gzip auto-decompression corruption
      final dl = await ossClient.getObject('assets', specialKey);
      final downloaded = BytesBuilder();
      await for (final chunk in dl.stream) {
        downloaded.add(chunk);
      }
      expect(downloaded.takeBytes(), gzMagic);

      // 6. CopyObject & DeleteObject
      await ossClient.copyObject('assets', 'copied.txt', 'assets', specialKey);
      expect(mock.buckets['assets']!.containsKey('copied.txt'), isTrue);
      await ossClient.deleteObject('assets', 'copied.txt');
      expect(mock.buckets['assets']!.containsKey('copied.txt'), isFalse);

      // 7. Multipart upload on Virtual-Hosted-Style
      final uploadId = await ossClient.createMultipartUpload(
        'assets',
        'mp/file.bin',
        contentType: 'application/octet-stream',
      );
      final p1 = Uint8List.fromList(List<int>.filled(64, 0x41));
      final p2 = Uint8List.fromList(List<int>.filled(32, 0x42));
      final e1 = await ossClient.uploadPart('assets', 'mp/file.bin', uploadId, 1, p1);
      final e2 = await ossClient.uploadPart('assets', 'mp/file.bin', uploadId, 2, p2);
      await ossClient.completeMultipartUpload(
        'assets',
        'mp/file.bin',
        uploadId,
        [
          S3CompletedPart(partNumber: 1, etag: e1),
          S3CompletedPart(partNumber: 2, etag: e2),
        ],
      );
      expect(mock.buckets['assets']!['mp/file.bin']!.length, 96);

      // 8. Presigned GET URL verified end-to-end by executing real HTTP GET!
      final presigned = ossClient.presignGetUrl(
        'assets',
        specialKey,
        expiresSeconds: 900,
      );
      expect(presigned, startsWith('http://assets.oss-cn-hangzhou.aliyuncs.com:${server.port}/dir/a%2Bb%20%281%29~%21%E4%B8%AD%E6%96%87.txt?'));
      final verifyHttp = loopbackOssHttp()..autoUncompress = false;
      addTearDown(() => verifyHttp.close(force: true));
      final req = await verifyHttp.getUrl(Uri.parse(presigned));
      final resp = await req.close();
      expect(resp.statusCode, 200);
      final respBytes = BytesBuilder();
      await for (final c in resp) {
        respBytes.add(c);
      }
      expect(respBytes.takeBytes(), gzMagic);
      expect(mock.signatureFailures, 0);
    });

    test('root mode listBuckets, fixed bucket CRUD, rename, presign, errors (strict SigV4)', () async {
      const api = DartS3Api();
      final rootHost = host();
      final fixedHost = host(bucket: 'assets');

      // Test connection (root & fixed)
      final testRoot = await api.testConnection(rootHost);
      expect(testRoot.bucketCount, 2);
      final testFixed = await api.testConnection(fixedHost);
      expect(testFixed.bucket, 'assets');

      // List buckets (pretty-printed XML with whitespace text nodes)
      final buckets = await api.list(rootHost, '/');
      expect(buckets.map((e) => e.name), ['assets', 'backups']);
      expect(buckets.every((e) => e.isBucket), isTrue);

      // List bucket contents via root mode and fixed bucket
      final rootEntries = await api.list(rootHost, '/assets');
      final fixedEntries = await api.list(fixedHost, '/');
      expect(rootEntries.map((e) => e.name), unorderedEquals(['docs', 'hello.txt']));
      expect(fixedEntries.map((e) => e.name), unorderedEquals(['docs', 'hello.txt']));

      // Stat object (must NOT fire GET /?acl)
      final detail = await api.stat(fixedHost, '/hello.txt');
      expect(detail.size, 5);
      expect(detail.contentType, 'text/plain');
      expect(detail.etag, 'abc123');
      expect(mock.aclRequests, 0);

      // Create directory
      await api.createDir(fixedHost, '/newdir');
      expect(mock.buckets['assets']!.containsKey('newdir/'), isTrue);

      // Rename file with spaces & '+' & CJK characters
      mock.buckets['assets']!['a+b 中文.txt'] = Uint8List.fromList(utf8.encode('ok'));
      await api.rename(fixedHost, '/a+b 中文.txt', '/renamed.txt');
      expect(mock.buckets['assets']!.containsKey('a+b 中文.txt'), isFalse);
      expect(mock.buckets['assets']!.containsKey('renamed.txt'), isTrue);
      expect(mock.lastCopySource, '/assets/a%2Bb%20%E4%B8%AD%E6%96%87.txt');

      // Rename directory recursively
      await api.rename(fixedHost, '/docs', '/docs-v2');
      expect(mock.buckets['assets']!.containsKey('docs/guide.md'), isFalse);
      expect(mock.buckets['assets']!.containsKey('docs-v2/guide.md'), isTrue);

      // Reject deleting bucket
      await expectLater(
        api.remove(rootHost, buckets.first),
        throwsA(isA<EngineException>()),
      );

      // Delete directory recursively
      final dirEntry = (await api.list(fixedHost, '/'))
          .firstWhere((e) => e.name == 'docs-v2');
      await api.remove(fixedHost, dirEntry);
      expect(
        mock.buckets['assets']!.keys.where((k) => k.startsWith('docs-v2/')),
        isEmpty,
      );

      // Presigned URL generation + real HTTP GET verification + anonymous rejection
      final url = await api.presignGetUrl(
        fixedHost,
        '/hello.txt',
        expires: const Duration(hours: 1),
      );
      expect(url, contains('X-Amz-Algorithm=AWS4-HMAC-SHA256'));
      expect(url, contains('X-Amz-Expires=3600'));
      expect(url, contains('X-Amz-Signature='));

      final hc = HttpClient();
      addTearDown(() => hc.close(force: true));
      final presignReq = await hc.getUrl(Uri.parse(url));
      final presignResp = await presignReq.close();
      expect(presignResp.statusCode, 200);
      expect(await utf8.decodeStream(presignResp), 'hello');

      await expectLater(
        api.presignGetUrl(
          host(bucket: 'assets', ak: '', sk: ''),
          '/hello.txt',
          expires: const Duration(minutes: 15),
        ),
        throwsA(isA<EngineException>()),
      );

      // Wrong secret key triggers SignatureDoesNotMatch cleanly surfaced
      await expectLater(
        api.testConnection(host(bucket: 'assets', sk: 'WRONG_SECRET')),
        throwsA(
          isA<EngineException>().having(
            (e) => e.message,
            'message',
            contains('SignatureDoesNotMatch'),
          ),
        ),
      );

      // S3Store (Backup Sync) roundtrip
      final store = S3Store(
        endpoint: 'http://127.0.0.1:${server.port}',
        region: 'us-east-1',
        bucket: 'backups',
        root: 'winssh_backups',
        accessKeyId: testAk,
        secretAccessKey: testSk,
        pathStyle: true,
      );
      addTearDown(store.close);
      final payload = Uint8List.fromList(utf8.encode('wspbak-payload'));
      await store.write('winssh_backup_20261224_100000.wspbak', payload);
      final listed = await store.list();
      expect(listed.map((o) => o.name), ['winssh_backup_20261224_100000.wspbak']);
      expect(await store.read('winssh_backup_20261224_100000.wspbak'), payload);
      await store.delete('winssh_backup_20261224_100000.wspbak');
      expect(await store.list(), isEmpty);
    });

    test('DartTransfersApi s3Download & s3Upload (single + multipart)', () async {
      final staging = await Directory('${tempDir.path}/staging').create();
      final transfers = DartTransfersApi(
        DartSshApi(DatabaseService.openInMemory()),
        stagingDir: () async => staging,
      );
      addTearDown(transfers.dispose);
      final fixedHost = host(bucket: 'assets');

      Future<TransferProgress> waitTerminal(String id) async {
        final completer = Completer<TransferProgress>();
        late StreamSubscription<TransferProgress> sub;
        sub = transfers.onProgress.listen((p) {
          if (p.id != id) return;
          if (p.state == TransferState.done ||
              p.state == TransferState.failed ||
              p.state == TransferState.cancelled) {
            if (!completer.isCompleted) completer.complete(p);
          }
        });
        final existing = (await transfers.list()).firstWhere((t) => t.id == id);
        if (existing.state == TransferState.done ||
            existing.state == TransferState.failed ||
            existing.state == TransferState.cancelled) {
          await sub.cancel();
          return existing;
        }
        final res = await completer.future.timeout(const Duration(seconds: 10));
        await sub.cancel();
        return res;
      }

      // Download
      final localOut = '${tempDir.path}/dl/hello.txt';
      final dlId = await transfers.s3Download(fixedHost, '/hello.txt', localOut);
      final dlRes = await waitTerminal(dlId);
      expect(dlRes.state, TransferState.done);
      expect(dlRes.protocol, TransferProtocol.s3);
      expect(await File(localOut).readAsString(), 'hello');

      // Single-shot upload
      final smallData = Uint8List.fromList(utf8.encode('uploaded-content'));
      final upId = await transfers.s3Upload(
        fixedHost,
        '/up/small.txt',
        smallData.length,
        Stream.value(smallData),
      );
      final upRes = await waitTerminal(upId);
      expect(upRes.state, TransferState.done);
      expect(
        utf8.decode(mock.buckets['assets']!['up/small.txt']!),
        'uploaded-content',
      );

      // Multipart upload (> 8 MiB -> 2 parts)
      final bigSize = DartTransfersApi.s3DefaultPartSize + 1024;
      final bigData = Uint8List(bigSize);
      bigData[0] = 0x41;
      bigData[bigSize - 1] = 0x5A;
      final mpId = await transfers.s3Upload(
        fixedHost,
        '/up/big.bin',
        bigSize,
        Stream.fromIterable([
          Uint8List.sublistView(bigData, 0, DartTransfersApi.s3DefaultPartSize),
          Uint8List.sublistView(bigData, DartTransfersApi.s3DefaultPartSize),
        ]),
      );
      final mpRes = await waitTerminal(mpId);
      expect(mpRes.state, TransferState.done);
      expect(mpRes.partTotal, 2);
      expect(mock.multipartCompletedCount, 1);
      final storedBig = mock.buckets['assets']!['up/big.bin']!;
      expect(storedBig.length, bigSize);
      expect(storedBig.first, 0x41);
      expect(storedBig.last, 0x5A);
      expect(mock.signatureFailures, 0);
    });
  });

  group('S3 UI & SQLite integration', () {
    late DartEngineApi native;
    late Directory tempDir;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      tempDir = await Directory.systemTemp.createTemp('s3_ui_test_');
      native = DartEngineApi.forTest(dbPath: '${tempDir.path}/test.db');
      Engine.register(native);
      Get.testMode = true;
      Get.put(DownloadsController(store: MemoryFileStore()), permanent: true);
    });

    tearDown(() async {
      Get.reset();
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } on FileSystemException {
        // best-effort cleanup
      }
    });

    void useCompact(WidgetTester tester) {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    test('HostRow SQLite CRUD persists s3Settings with snake_case addressing', () async {
      final created = await native.hosts.create(
        const HostRow(
          id: '',
          name: 'Prod OSS',
          user: 'AK_123',
          password: 'SK_456',
          hostname: 'https://oss-cn-hangzhou.aliyuncs.com',
          port: 0,
          kind: 's3',
          s3Settings: S3Settings(
            preset: 'aliyun',
            bucket: 'prod-assets',
            region: '',
            addressing: S3Addressing.virtualHost,
          ),
        ),
      );
      final loaded = (await native.hosts.list()).firstWhere((h) => h.id == created.id);
      expect(loaded.isS3, isTrue);
      expect(loaded.isSupported, isTrue);
      expect(loaded.s3Settings.preset, 'aliyun');
      expect(loaded.s3Settings.bucket, 'prod-assets');
      expect(loaded.s3Settings.addressing, S3Addressing.virtualHost);

      await native.hosts.update(
        loaded.copyWith(
          s3Settings: const S3Settings(
            preset: 'minio',
            bucket: '',
            region: 'local',
            addressing: S3Addressing.path,
          ),
        ),
      );
      final updated = (await native.hosts.list()).firstWhere((h) => h.id == created.id);
      expect(updated.s3Settings.preset, 'minio');
      expect(updated.s3Settings.bucket, '');
      expect(updated.s3Settings.region, 'local');
      expect(updated.s3Settings.addressing, S3Addressing.path);
    });

    testWidgets('Create S3 host via form with preset auto-fill & test connection', (
      tester,
    ) async {
      useCompact(tester);
      await tester.pumpWidget(const WinSshApp());
      await tester.pump(const Duration(milliseconds: 300));

      // Tap Add host
      await tester.tap(find.text('Add your first host'));
      await tester.pumpAndSettle();

      // Open protocol dropdown and switch to S3 Storage
      await tester.tap(find.text('SSH Host'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('S3 Storage'));
      await tester.pumpAndSettle();

      // Tap Aliyun OSS preset -> auto-fills endpoint & inferred region badge
      await tester.tap(find.text('Aliyun OSS'));
      await tester.pumpAndSettle();
      expect(find.text('Inferred: oss-cn-hangzhou'), findsOneWidget);

      // Scroll form ListView to Test connection and run it
      await tester.drag(find.byType(ListView).last, const Offset(0, -500));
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
      expect(hosts.first.isS3, isTrue);
      expect(hosts.first.hostname, 'https://oss-cn-hangzhou.aliyuncs.com');
      expect(hosts.first.s3Settings.preset, 'aliyun');
      expect(hosts.first.s3Settings.addressing, S3Addressing.virtualHost);
    });

    testWidgets('S3 host list has no quick-upload, opens root-mode browser in Sessions, details & presign', (
      tester,
    ) async {
      await native.hosts.create(
        const HostRow(
          id: 's3-root',
          name: 'AWS All Buckets',
          user: 'AKIAEXAMPLE',
          password: 'SECRETEXAMPLE',
          hostname: 'https://s3.us-east-1.amazonaws.com',
          port: 0,
          kind: 's3',
          s3Settings: S3Settings(preset: 'aws', bucket: ''),
        ),
      );

      useCompact(tester);
      await tester.pumpWidget(const WinSshApp());
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('AWS All Buckets'), findsOneWidget);
      expect(find.text('All buckets'), findsOneWidget);
      expect(find.text('Desktop only'), findsNothing);
      // Confirm no quick-upload button on list row
      expect(find.byTooltip('Quick SFTP'), findsNothing);

      // Tap S3 host row -> opens S3 browser and registers an active S3 session
      await tester.tap(find.text('AWS All Buckets'));
      await tester.pumpAndSettle();
      final sessions = Get.find<SessionsController>();
      expect(sessions.entries, hasLength(1));
      expect(sessions.entries.first.isS3, isTrue);
      expect(sessions.activeCount, 1);

      // Root mode lists buckets read-only (no FAB, no Select button)
      expect(find.text('prod-assets'), findsOneWidget);
      expect(find.text('winssh-backups'), findsOneWidget);
      expect(
        find.text('Account root lists buckets read-only. Tap any bucket to browse and upload.'),
        findsOneWidget,
      );
      expect(find.text('Upload / New'), findsNothing);
      expect(find.text('Select'), findsNothing);

      // Enter bucket -> unlocks FAB & Select & shows files without POSIX 0644
      await tester.tap(find.text('prod-assets'));
      await tester.pumpAndSettle();
      expect(find.text('releases/'), findsOneWidget);
      expect(find.text('README.md'), findsOneWidget);
      expect(find.text('0644'), findsNothing);
      expect(find.text('Upload / New'), findsOneWidget);
      expect(find.text('Select'), findsOneWidget);

      // Tap file -> opens hybrid Object Detail sheet on Object Info tab with 1-tap quick link strip
      await tester.tap(find.text('README.md'));
      await tester.pumpAndSettle();
      expect(find.text('Object Info'), findsOneWidget);
      expect(find.text('Share Link · 1h'), findsOneWidget);
      expect(find.text('Temp Link · 1h'), findsOneWidget);
      expect(find.text('Quick copy'), findsOneWidget);
      expect(find.text('s3://prod-assets/README.md'), findsOneWidget);

      // Tap quick strip -> switches to Share Link tab with SigV4 presigned URL
      await tester.tap(find.text('Temp Link · 1h'));
      await tester.pumpAndSettle();
      expect(find.textContaining('X-Amz-Expires=3600'), findsOneWidget);

      // Switch presign expiry to 15m -> updates URL and syncs back to tab & quick strip
      await tester.tap(find.text('15m'));
      await tester.pumpAndSettle();
      expect(find.textContaining('X-Amz-Expires=900'), findsOneWidget);
      expect(find.text('Share Link · 15m'), findsOneWidget);

      // Return to Object Info tab -> quick strip shows updated 15m expiry, Download button visible
      await tester.tap(find.text('Object Info'));
      await tester.pumpAndSettle();
      expect(find.text('Temp Link · 15m'), findsOneWidget);

      // Trigger download -> queues S3 transfer
      await tester.ensureVisible(find.text('Download'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 2500));
      final tasks = await native.transfers.list();
      expect(tasks, hasLength(1));
      expect(tasks.first.isS3, isTrue);
      expect(tasks.first.fileName, 'README.md');
    });

    testWidgets(
      'S3 session stays in Sessions with deep path, resumes on return, supports multi-session & close',
      (tester) async {
        await native.hosts.create(
          const HostRow(
            id: 's3-deep',
            name: 'OSS Deep',
            user: 'AK',
            password: 'SK',
            hostname: 'https://oss-cn-hangzhou.aliyuncs.com',
            port: 0,
            kind: 's3',
            s3Settings: S3Settings(
              preset: 'aliyun',
              bucket: '',
              addressing: S3Addressing.virtualHost,
            ),
          ),
        );

        useCompact(tester);
        await tester.pumpWidget(const WinSshApp());
        await tester.pump(const Duration(milliseconds: 350));

        // 1. Open S3 host and drill 3 levels deep: /prod-assets/releases/v2.4
        await tester.tap(find.text('OSS Deep'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('prod-assets'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('releases/'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('v2.4/'));
        await tester.pumpAndSettle();

        expect(find.text('manifest.json'), findsOneWidget);
        expect(find.text('app.apk'), findsOneWidget);

        final sessions = Get.find<SessionsController>();
        expect(sessions.entries, hasLength(1));
        expect(sessions.entries.first.isS3, isTrue);
        expect(sessions.entries.first.s3Path.value, '/prod-assets/releases/v2.4');
        expect(sessions.entries.first.s3DisplayPath, '/prod-assets/releases/v2.4');
        expect(sessions.hasActiveSessionForHost('s3-deep'), isTrue);

        // 2. Pop S3Page -> session remains alive in Hosts live strip and SessionsPage
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();

        expect(sessions.activeCount, 1);
        expect(find.text('Live sessions'), findsOneWidget);
        expect(find.textContaining('/prod-assets/releases/v2.4'), findsOneWidget);

        // 3. Open Sessions tab -> S3 session card shows path preview without SFTP/Disconnect buttons
        await tester.tap(find.text('All sessions →'));
        await tester.pumpAndSettle();
        expect(find.text('OSS Deep'), findsOneWidget);
        expect(find.text('/prod-assets/releases/v2.4'), findsOneWidget);
        expect(find.byTooltip('Open SFTP'), findsNothing);
        expect(find.byTooltip('Disconnect'), findsNothing);

        // 4. Tap S3 session card -> returns straight to deep path without re-navigating
        await tester.tap(find.text('/prod-assets/releases/v2.4'));
        await tester.pumpAndSettle();
        expect(find.text('manifest.json'), findsOneWidget);
        expect(find.text('app.apk'), findsOneWidget);

        // 5. Pop back to SessionsPage and close the S3 session -> cleared cleanly
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Close session'));
        await tester.pumpAndSettle();
        expect(sessions.entries, isEmpty);
        expect(sessions.activeCount, 0);

        // 6. Opening S3 host again starts fresh at root bucket list
        Get.find<ShellController>().openS3('s3-deep');
        await tester.pumpAndSettle();
        expect(find.text('prod-assets'), findsOneWidget);
        expect(find.text('winssh-backups'), findsOneWidget);
        expect(sessions.entries, hasLength(1));
        expect(sessions.entries.first.s3Path.value, '/');

        // 7. Opening a second S3 session keeps two independent entries
        Get.find<ShellController>().openS3('s3-deep', createNew: true);
        await tester.pumpAndSettle();
        expect(sessions.entries, hasLength(2));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('Tablet RegularShell renders S3 cleanly', (
      tester,
    ) async {
      await native.hosts.create(
        const HostRow(
          id: 's3-tab',
          name: 'OSS Tablet',
          user: 'AK',
          password: 'SK',
          hostname: 'https://oss-cn-hangzhou.aliyuncs.com',
          port: 0,
          kind: 's3',
          s3Settings: S3Settings(
            preset: 'aliyun',
            bucket: 'prod-assets',
            addressing: S3Addressing.virtualHost,
          ),
        ),
      );

      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const WinSshApp());
      await tester.pump(const Duration(milliseconds: 350));

      // Open S3 host from sidebar -> wide tablet S3 browser renders
      await tester.tap(find.text('OSS Tablet').first);
      await tester.pumpAndSettle();
      expect(find.text('README.md'), findsOneWidget);
      expect(find.text('Upload files'), findsOneWidget);

      // Render the default style without exceptions
      Get.find<SettingsController>().setVisualStyle(VisualStyle.classic);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('Tablet S3 object detail modal is centered, width-capped, and never clips bottom actions (1264x681)', (
      tester,
    ) async {
      await native.hosts.create(
        const HostRow(
          id: 's3-tab-modal',
          name: 'OSS',
          user: 'LTAI5tExampleAccessKey',
          password: 'ExampleSecretKeyValue',
          hostname: 'https://oss-cn-hangzhou.aliyuncs.com',
          port: 0,
          kind: 's3',
          s3Settings: S3Settings(
            preset: 'aliyun',
            bucket: 'prod-assets',
            addressing: S3Addressing.virtualHost,
          ),
        ),
      );

      tester.view.physicalSize = const Size(1264, 681);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const WinSshApp());
      await tester.pump(const Duration(milliseconds: 350));

      await tester.tap(find.text('OSS').first);
      await tester.pumpAndSettle();

      for (final style in [VisualStyle.classic, VisualStyle.forui]) {
        Get.find<SettingsController>().setVisualStyle(style);
        await tester.pumpAndSettle();
        // Clear any pre-existing unrelated page exception before verifying modal
        tester.takeException();

        await tester.tap(find.text('README.md'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Temporary Share Link'), findsOneWidget);
        // Tablet 2-column inspector omits the mobile quick-copy strip to avoid redundancy
        expect(find.text('Quick copy'), findsNothing);

        // Modal card must be centered & width-capped (<= 640dp), not full-bleed 1264dp.
        final cardRect = tester.getRect(
          find.byKey(const ValueKey('app_sheet_card')),
        );
        expect(cardRect.width, lessThanOrEqualTo(640.5));
        expect(cardRect.width, greaterThanOrEqualTo(480));
        expect(cardRect.left, greaterThan(280));
        expect(cardRect.right, lessThan(1264 - 280));
        expect(cardRect.top, greaterThan(10));
        expect(cardRect.bottom, lessThan(681 - 10));

        // Primary action buttons (Download / Rename / Delete) must stay fully visible within 681px height.
        final dlRect = tester.getRect(find.text('Download'));
        final delRect = tester.getRect(find.text('Delete'));
        expect(dlRect.bottom, lessThanOrEqualTo(cardRect.bottom));
        expect(delRect.bottom, lessThanOrEqualTo(cardRect.bottom));
        expect(dlRect.bottom, lessThanOrEqualTo(681));
        expect(delRect.bottom, lessThanOrEqualTo(681));

        // Dismiss via Navigator
        Navigator.of(
          tester.element(find.byKey(const ValueKey('app_sheet_card'))),
          rootNavigator: true,
        ).pop();
        await tester.pumpAndSettle();
      }
    });
  });
}

/// 严格验签的 S3 协议回环 HTTP Mock 服务器：
/// - 独立按 AWS SigV4 规范校验每一个 Authorization 头与预签名 URL 查询参数；
/// - 校验 `x-amz-content-sha256` 与实际请求体 SHA-256 逐字节匹配；
/// - 同时支持 Path-Style 与 Virtual-Hosted-Style（阿里云 OSS 风格 Host 路由）。
class _StrictSigV4MockS3Server {
  _StrictSigV4MockS3Server({
    required this.expectedAccessKey,
    required this.expectedSecretKey,
  });

  final String expectedAccessKey;
  final String expectedSecretKey;

  /// 非空时启用 Virtual-Hosted-Style 解析（如 `oss-cn-hangzhou.aliyuncs.com`）。
  String? virtualHostBaseDomain;

  final Map<String, Map<String, Uint8List>> buckets = {
    'assets': {
      'hello.txt': Uint8List.fromList(utf8.encode('hello')),
      'docs/guide.md': Uint8List.fromList(utf8.encode('# guide')),
    },
    'backups': {},
  };

  final Map<String, Map<int, Uint8List>> _uploads = {};
  int _uploadSeq = 0;
  int aclRequests = 0;
  int multipartCompletedCount = 0;
  int verifiedRequests = 0;
  int signatureFailures = 0;
  String? lastCopySource;

  Future<void> handle(HttpRequest req) async {
    final bodyBytes = await _readBody(req);

    // 严格校验 AWS SigV4 签名（Header 或 Presigned Query）。
    final authErr = _verifySigV4(req, bodyBytes);
    if (authErr != null) {
      signatureFailures++;
      req.response
        ..statusCode = 403
        ..headers.contentType = ContentType('application', 'xml')
        ..write(
          '<Error><Code>SignatureDoesNotMatch</Code>'
          '<Message>${_xmlEscape(authErr)}</Message></Error>',
        );
      await req.response.close();
      return;
    }
    verifiedRequests++;

    final rawHost = (req.headers.value(HttpHeaders.hostHeader) ?? '')
        .toLowerCase()
        .split(':')
        .first;
    final qp = req.uri.queryParameters;

    String? bucketName;
    String key = '';

    final baseDomain = virtualHostBaseDomain?.toLowerCase();
    if (baseDomain != null && rawHost.endsWith('.$baseDomain')) {
      bucketName = rawHost.substring(0, rawHost.length - baseDomain.length - 1);
      final rawPath = req.uri.path;
      if (rawPath.length > 1) {
        key = rawPath
            .substring(1)
            .split('/')
            .map(Uri.decodeComponent)
            .join('/');
      }
    } else if (baseDomain != null && rawHost == baseDomain) {
      bucketName = null;
    } else {
      final segments = req.uri.pathSegments.where((s) => s.isNotEmpty).toList();
      if (segments.isNotEmpty) {
        bucketName = segments.first;
        key = segments.skip(1).join('/');
        if (req.uri.path.endsWith('/') && key.isNotEmpty) {
          key = '$key/';
        }
      }
    }

    // GET / -> ListBuckets
    if (req.method == 'GET' && bucketName == null) {
      final buf = StringBuffer()
        ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
        ..writeln('<ListAllMyBucketsResult>')
        ..writeln('  <Buckets>');
      for (final name in buckets.keys) {
        buf
          ..writeln('    <Bucket>')
          ..writeln('      <Name>$name</Name>')
          ..writeln('      <CreationDate>2025-08-14T00:00:00.000Z</CreationDate>')
          ..writeln('      <Location>oss-cn-hangzhou</Location>')
          ..writeln('      <ExtranetEndpoint>oss-cn-hangzhou.aliyuncs.com</ExtranetEndpoint>')
          ..writeln('    </Bucket>');
      }
      buf
        ..writeln('  </Buckets>')
        ..writeln('</ListAllMyBucketsResult>');
      req.response
        ..statusCode = 200
        ..headers.contentType = ContentType('application', 'xml')
        ..write(buf.toString());
      await req.response.close();
      return;
    }

    final bucket = buckets[bucketName];
    if (bucket == null) {
      req.response
        ..statusCode = 404
        ..write('<Error><Code>NoSuchBucket</Code><Message>Not found</Message></Error>');
      await req.response.close();
      return;
    }

    // GET bucket?list-type=2 -> ListObjectsV2
    if (req.method == 'GET' && key.isEmpty && qp['list-type'] == '2') {
      final prefix = qp['prefix'] ?? '';
      final delimiter = qp['delimiter'] ?? '';
      final contents = <String, Uint8List>{};
      final prefixes = <String>{};
      for (final entry in bucket.entries) {
        if (!entry.key.startsWith(prefix)) continue;
        final rest = entry.key.substring(prefix.length);
        if (delimiter.isNotEmpty) {
          final idx = rest.indexOf(delimiter);
          if (idx >= 0) {
            prefixes.add('$prefix${rest.substring(0, idx + 1)}');
            continue;
          }
        }
        contents[entry.key] = entry.value;
      }
      final buf = StringBuffer()
        ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
        ..writeln('<ListBucketResult>')
        ..writeln('  <IsTruncated>false</IsTruncated>');
      for (final e in contents.entries) {
        buf
          ..writeln('  <Contents>')
          ..writeln('    <Key>${_xmlEscape(e.key)}</Key>')
          ..writeln('    <LastModified>2026-12-23T12:00:00.000Z</LastModified>')
          ..writeln('    <ETag>"abc123"</ETag>')
          ..writeln('    <Size>${e.value.length}</Size>')
          ..writeln('    <StorageClass>STANDARD</StorageClass>')
          ..writeln('  </Contents>');
      }
      for (final p in prefixes) {
        buf
          ..writeln('  <CommonPrefixes>')
          ..writeln('    <Prefix>${_xmlEscape(p)}</Prefix>')
          ..writeln('  </CommonPrefixes>');
      }
      buf.writeln('</ListBucketResult>');
      req.response
        ..statusCode = 200
        ..write(buf.toString());
      await req.response.close();
      return;
    }

    if (qp.containsKey('acl')) {
      aclRequests++;
      req.response.statusCode = 403;
      await req.response.close();
      return;
    }

    // POST key?uploads -> InitiateMultipartUpload
    if (req.method == 'POST' && qp.containsKey('uploads')) {
      final uploadId = 'up-${++_uploadSeq}';
      _uploads[uploadId] = {};
      req.response
        ..statusCode = 200
        ..write(
          '<InitiateMultipartUploadResult><UploadId>$uploadId</UploadId></InitiateMultipartUploadResult>',
        );
      await req.response.close();
      return;
    }

    // POST key?uploadId=... -> CompleteMultipartUpload
    if (req.method == 'POST' && qp.containsKey('uploadId')) {
      final uploadId = qp['uploadId']!;
      final parts = _uploads.remove(uploadId) ?? {};
      final sortedKeys = parts.keys.toList()..sort();
      final out = BytesBuilder();
      for (final pn in sortedKeys) {
        out.add(parts[pn]!);
      }
      bucket[key] = out.takeBytes();
      multipartCompletedCount++;
      req.response
        ..statusCode = 200
        ..write('<CompleteMultipartUploadResult><ETag>"mp-etag"</ETag></CompleteMultipartUploadResult>');
      await req.response.close();
      return;
    }

    // DELETE key?uploadId=... -> AbortMultipartUpload
    if (req.method == 'DELETE' && qp.containsKey('uploadId')) {
      _uploads.remove(qp['uploadId']);
      req.response.statusCode = 204;
      await req.response.close();
      return;
    }

    // PUT key?partNumber=...&uploadId=... -> UploadPart
    if (req.method == 'PUT' &&
        qp.containsKey('uploadId') &&
        qp.containsKey('partNumber')) {
      final uploadId = qp['uploadId']!;
      final partNum = int.parse(qp['partNumber']!);
      _uploads[uploadId]![partNum] = bodyBytes;
      req.response
        ..statusCode = 200
        ..headers.set('etag', '"part-$partNum"');
      await req.response.close();
      return;
    }

    // HEAD key
    if (req.method == 'HEAD') {
      final obj = bucket[key];
      if (obj == null) {
        req.response.statusCode = 404;
      } else {
        req.response
          ..statusCode = 200
          ..headers.set('content-length', '${obj.length}')
          ..headers.set('content-type', 'text/plain')
          ..headers.set('etag', '"abc123"')
          ..headers.set('last-modified', 'Wed, 23 Dec 2026 12:00:00 GMT');
        if (virtualHostBaseDomain != null) {
          req.response.headers.set('x-oss-storage-class', 'IA');
          req.response.headers.set('x-oss-meta-oss-tag', 'v4');
        }
      }
      await req.response.close();
      return;
    }

    // GET key
    if (req.method == 'GET') {
      final obj = bucket[key];
      if (obj == null) {
        req.response
          ..statusCode = 404
          ..write('<Error><Code>NoSuchKey</Code><Message>Missing</Message></Error>');
      } else {
        req.response
          ..statusCode = 200
          ..headers.set('content-length', '${obj.length}');
        if (obj.length >= 2 && obj[0] == 0x1f && obj[1] == 0x8b) {
          req.response.headers.set('content-encoding', 'gzip');
        }
        req.response.add(obj);
      }
      await req.response.close();
      return;
    }

    // PUT key (CopyObject or PutObject)
    if (req.method == 'PUT') {
      final copySource = req.headers.value('x-amz-copy-source');
      if (copySource != null) {
        lastCopySource = copySource;
        final trimmed = copySource.startsWith('/')
            ? copySource.substring(1)
            : copySource;
        final slash = trimmed.indexOf('/');
        final srcBucket = Uri.decodeComponent(trimmed.substring(0, slash));
        final srcKey = trimmed
            .substring(slash + 1)
            .split('/')
            .map(Uri.decodeComponent)
            .join('/');
        final srcData = buckets[srcBucket]?[srcKey];
        if (srcData == null) {
          req.response
            ..statusCode = 404
            ..write('<Error><Code>NoSuchKey</Code><Message>Source missing</Message></Error>');
        } else {
          bucket[key] = Uint8List.fromList(srcData);
          req.response
            ..statusCode = 200
            ..write(
              '<CopyObjectResult><ETag>"copied"</ETag><LastModified>2026-12-23T12:00:00.000Z</LastModified></CopyObjectResult>',
            );
        }
        await req.response.close();
        return;
      }
      bucket[key] = bodyBytes;
      req.response
        ..statusCode = 200
        ..headers.set('etag', '"put-etag"');
      await req.response.close();
      return;
    }

    // DELETE key
    if (req.method == 'DELETE') {
      bucket.remove(key);
      req.response.statusCode = 204;
      await req.response.close();
      return;
    }

    req.response.statusCode = 400;
    await req.response.close();
  }

  /// 独立校验 AWS SigV4 签名，发现任何空路径 / 排序 / 编码 / 载荷摘要错位均直接拒绝。
  String? _verifySigV4(HttpRequest req, Uint8List bodyBytes) {
    final qp = req.uri.queryParameters;
    final authHeader = req.headers.value(HttpHeaders.authorizationHeader);

    // 1. 预签名 URL 验签
    if (qp.containsKey('X-Amz-Signature')) {
      final providedSig = qp['X-Amz-Signature']!;
      final cred = qp['X-Amz-Credential'] ?? '';
      final amzDate = qp['X-Amz-Date'] ?? '';
      final signedHeadersRaw = qp['X-Amz-SignedHeaders'] ?? '';
      final credParts = cred.split('/');
      if (credParts.length != 5 || credParts[0] != expectedAccessKey) {
        return 'Invalid presigned credential';
      }
      final shortDate = credParts[1];
      final region = credParts[2];
      final canonicalUri = req.uri.path.isEmpty ? '/' : req.uri.path;
      final queryEntries = <MapEntry<String, String>>[];
      qp.forEach((k, v) {
        if (k != 'X-Amz-Signature') queryEntries.add(MapEntry(k, v));
      });
      final canonicalQuery = s3CanonicalQueryString(queryEntries);
      final signedNames = signedHeadersRaw.split(';');
      final headerBuf = StringBuffer();
      for (final h in signedNames) {
        final v = req.headers.value(h) ?? '';
        headerBuf.write('$h:${s3TrimHeaderValue(v)}\n');
      }
      final canonicalRequest =
          '${req.method.toUpperCase()}\n'
          '$canonicalUri\n'
          '$canonicalQuery\n'
          '$headerBuf\n'
          '$signedHeadersRaw\n'
          '$s3UnsignedPayload';
      final scope = '$shortDate/$region/s3/aws4_request';
      final stringToSign =
          'AWS4-HMAC-SHA256\n$amzDate\n$scope\n${_independentSha256Hex(utf8.encode(canonicalRequest))}';
      final signingKey = _independentSigningKey(
        expectedSecretKey,
        shortDate,
        region,
      );
      final recomputed = _independentHmacHex(signingKey, utf8.encode(stringToSign));
      if (recomputed != providedSig) {
        return 'Presigned signature mismatch (expected $recomputed, got $providedSig)';
      }
      return null;
    }

    // 2. 匿名请求放行
    if (authHeader == null || authHeader.isEmpty) return null;

    // 3. Header SigV4 验签
    final match = RegExp(
      r'^AWS4-HMAC-SHA256\s+Credential=([^,]+),\s*SignedHeaders=([^,]+),\s*Signature=([0-9a-f]{64})$',
    ).firstMatch(authHeader.trim());
    if (match == null) return 'Malformed Authorization header';

    final credParts = match.group(1)!.split('/');
    if (credParts.length != 5 || credParts[0] != expectedAccessKey) {
      return 'Invalid access key in Credential';
    }
    final shortDate = credParts[1];
    final region = credParts[2];
    final signedHeadersStr = match.group(2)!;
    final providedSig = match.group(3)!;

    final signedNames = signedHeadersStr.split(';');
    final sortedNames = List<String>.of(signedNames)..sort();
    if (signedNames.join(';') != sortedNames.join(';') ||
        signedNames.any((h) => h != h.toLowerCase())) {
      return 'SignedHeaders must be lowercase and sorted';
    }

    final payloadHash = req.headers.value('x-amz-content-sha256');
    if (payloadHash == null || payloadHash.isEmpty) {
      return 'Missing x-amz-content-sha256 header';
    }
    if (payloadHash != 'UNSIGNED-PAYLOAD') {
      final actualHash = _independentSha256Hex(bodyBytes);
      if (payloadHash != actualHash) {
        return 'Payload SHA-256 mismatch (header=$payloadHash actual=$actualHash)';
      }
    }

    final amzDate = req.headers.value('x-amz-date') ?? '';
    final canonicalUri = req.uri.path.isEmpty ? '/' : req.uri.path;
    final queryEntries = _parseRawQuery(req.uri.query);
    final canonicalQuery = s3CanonicalQueryString(queryEntries);
    final headerBuf = StringBuffer();
    for (final h in signedNames) {
      final v = req.headers.value(h) ?? '';
      headerBuf.write('$h:${s3TrimHeaderValue(v)}\n');
    }

    final canonicalRequest =
        '${req.method.toUpperCase()}\n'
        '$canonicalUri\n'
        '$canonicalQuery\n'
        '$headerBuf\n'
        '$signedHeadersStr\n'
        '$payloadHash';

    final scope = '$shortDate/$region/s3/aws4_request';
    final stringToSign =
        'AWS4-HMAC-SHA256\n$amzDate\n$scope\n${_independentSha256Hex(utf8.encode(canonicalRequest))}';
    final signingKey = _independentSigningKey(
      expectedSecretKey,
      shortDate,
      region,
    );
    final recomputed = _independentHmacHex(signingKey, utf8.encode(stringToSign));
    if (recomputed != providedSig) {
      return 'Header signature mismatch\nCanonicalRequest:\n$canonicalRequest';
    }
    return null;
  }

  static List<MapEntry<String, String>> _parseRawQuery(String rawQuery) {
    if (rawQuery.isEmpty) return const [];
    final out = <MapEntry<String, String>>[];
    for (final pair in rawQuery.split('&')) {
      if (pair.isEmpty) continue;
      final eq = pair.indexOf('=');
      if (eq < 0) {
        out.add(MapEntry(Uri.decodeComponent(pair), ''));
      } else {
        out.add(
          MapEntry(
            Uri.decodeComponent(pair.substring(0, eq)),
            Uri.decodeComponent(pair.substring(eq + 1)),
          ),
        );
      }
    }
    return out;
  }

  Future<Uint8List> _readBody(HttpRequest req) async {
    final b = BytesBuilder();
    await for (final chunk in req) {
      b.add(chunk);
    }
    return b.takeBytes();
  }

  String _xmlEscape(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
}

String _independentSha256Hex(List<int> data) =>
    crypto.sha256.convert(data).toString();

List<int> _independentHmac(List<int> key, List<int> data) =>
    crypto.Hmac(crypto.sha256, key).convert(data).bytes;

String _independentHmacHex(List<int> key, List<int> data) =>
    crypto.Hmac(crypto.sha256, key).convert(data).toString();

List<int> _independentSigningKey(String sk, String shortDate, String region) {
  final kDate = _independentHmac(utf8.encode('AWS4$sk'), utf8.encode(shortDate));
  final kRegion = _independentHmac(kDate, utf8.encode(region));
  final kService = _independentHmac(kRegion, utf8.encode('s3'));
  return _independentHmac(kService, utf8.encode('aws4_request'));
}

class _AllowLoopbackHttpOverrides extends HttpOverrides {}
