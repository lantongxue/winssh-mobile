import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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
import 'package:winssh/engine/ssh/dart_ssh_api.dart';
import 'package:winssh/engine/transfers/dart_transfers_api.dart';
import 'package:winssh/state/downloads_controller.dart';
import 'package:winssh/state/hosts_controller.dart';
import 'package:winssh/state/sessions_controller.dart';
import 'package:winssh/state/settings_controller.dart';
import 'package:winssh/ui/style.dart';

/// S3 协议完整测试套件：
/// 1. 领域逻辑（Region 推断 / 预设 / Endpoint 解析 / 路径规整 / SQLite 往返）；
/// 2. 真实 `DartS3Api` + `DartTransfersApi` 对接本地回环 Mock S3 HTTP 服务器；
/// 3. 手机/平板 UI 全流程（主机列表无快捷上传、无状态直开、表单预设与测试连接、
///    根模式只读列桶、桶内过滤/多选/详情预签名外链、经典 + 液态玻璃双体系）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('S3 domain helpers & presets', () {
    test('inferS3Region matches winssh-pro desktop rules', () {
      expect(
        inferS3Region('https://oss-cn-hangzhou.aliyuncs.com'),
        'oss-cn-hangzhou',
      );
      expect(
        inferS3Region('https://cos.ap-guangzhou.myqcloud.com/'),
        'ap-guangzhou',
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

  group('DartS3Api & DartTransfersApi wire tests (loopback HTTP mock)', () {
    late HttpServer server;
    late _MockS3Server mock;
    late Directory tempDir;
    HttpOverrides? prevOverrides;

    setUp(() async {
      prevOverrides = HttpOverrides.current;
      HttpOverrides.global = _AllowLoopbackHttpOverrides();
      tempDir = await Directory.systemTemp.createTemp('s3_wire_test_');
      mock = _MockS3Server();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen(mock.handle);
    });

    tearDown(() async {
      HttpOverrides.global = prevOverrides;
      await server.close(force: true);
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    HostRow host({String bucket = '', String ak = 'AKIA', String sk = 'SECRET'}) {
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

    test('root mode listBuckets, fixed bucket CRUD, rename, presign, errors', () async {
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

      // Presigned URL generation + anonymous rejection
      final url = await api.presignGetUrl(
        fixedHost,
        '/hello.txt',
        expires: const Duration(hours: 1),
      );
      expect(url, contains('X-Amz-Algorithm=AWS4-HMAC-SHA256'));
      expect(url, contains('X-Amz-Expires=3600'));
      expect(url, contains('X-Amz-Signature='));

      await expectLater(
        api.presignGetUrl(
          host(bucket: 'assets', ak: '', sk: ''),
          '/hello.txt',
          expires: const Duration(minutes: 15),
        ),
        throwsA(isA<EngineException>()),
      );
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

      // Switch to S3 Storage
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

    testWidgets('S3 host list has no quick-upload, opens stateless root-mode browser, details & presign', (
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

      // Tap S3 host row -> enters S3 browser directly without creating a Session
      await tester.tap(find.text('AWS All Buckets'));
      await tester.pumpAndSettle();
      expect(Get.find<SessionsController>().entries, isEmpty);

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

      // Tap file -> opens Object Detail & Presigned URL sheet
      await tester.tap(find.text('README.md'));
      await tester.pumpAndSettle();
      expect(find.text('Temporary Share Link'), findsOneWidget);
      expect(find.text('s3://prod-assets/README.md'), findsOneWidget);
      expect(find.textContaining('X-Amz-Expires=3600'), findsOneWidget);

      // Switch presign expiry to 15m
      await tester.tap(find.text('15m'));
      await tester.pumpAndSettle();
      expect(find.textContaining('X-Amz-Expires=900'), findsOneWidget);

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

    testWidgets('Tablet RegularShell & Liquid Glass render S3 cleanly', (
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

      // Switch to Liquid Glass style -> zero render exceptions
      Get.find<SettingsController>().setVisualStyle(VisualStyle.glass);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}

/// 最小 S3 协议回环 HTTP Mock 服务器（用于验证真实 DartS3Api / Minio / DartTransfersApi）。
class _MockS3Server {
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
  String? lastCopySource;

  Future<void> handle(HttpRequest req) async {
    final segments = req.uri.pathSegments.where((s) => s.isNotEmpty).toList();
    final qp = req.uri.queryParameters;

    // GET / -> ListBuckets (pretty-printed XML to test whitespace text nodes!)
    if (req.method == 'GET' && segments.isEmpty) {
      final buf = StringBuffer()
        ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
        ..writeln('<ListAllMyBucketsResult>')
        ..writeln('  <Buckets>');
      for (final name in buckets.keys) {
        buf
          ..writeln('    <Bucket>')
          ..writeln('      <Name>$name</Name>')
          ..writeln('      <CreationDate>2025-08-14T00:00:00.000Z</CreationDate>')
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

    final bucketName = segments.first;
    final bucket = buckets[bucketName];
    if (bucket == null) {
      req.response
        ..statusCode = 404
        ..write('<Error><Code>NoSuchBucket</Code><Message>Not found</Message></Error>');
      await req.response.close();
      return;
    }

    // GET /bucket?list-type=2 -> ListObjectsV2
    if (req.method == 'GET' && segments.length == 1 && qp['list-type'] == '2') {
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

    // Object key (preserve trailing slash when present)
    var key = segments.skip(1).join('/');
    if (req.uri.path.endsWith('/') && key.isNotEmpty) {
      key = '$key/';
    }

    if (qp.containsKey('acl')) {
      aclRequests++;
      req.response.statusCode = 403;
      await req.response.close();
      return;
    }

    // POST /bucket/key?uploads -> InitiateMultipartUpload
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

    // POST /bucket/key?uploadId=... -> CompleteMultipartUpload
    if (req.method == 'POST' && qp.containsKey('uploadId')) {
      final uploadId = qp['uploadId']!;
      await req.drain<void>();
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

    // DELETE /bucket/key?uploadId=... -> AbortMultipartUpload
    if (req.method == 'DELETE' && qp.containsKey('uploadId')) {
      _uploads.remove(qp['uploadId']);
      req.response.statusCode = 204;
      await req.response.close();
      return;
    }

    // PUT /bucket/key?partNumber=...&uploadId=... -> UploadPart
    if (req.method == 'PUT' &&
        qp.containsKey('uploadId') &&
        qp.containsKey('partNumber')) {
      final uploadId = qp['uploadId']!;
      final partNum = int.parse(qp['partNumber']!);
      final bytes = await _readBody(req);
      _uploads[uploadId]![partNum] = bytes;
      req.response
        ..statusCode = 200
        ..headers.set('etag', '"part-$partNum"');
      await req.response.close();
      return;
    }

    // HEAD /bucket/key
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
      }
      await req.response.close();
      return;
    }

    // GET /bucket/key
    if (req.method == 'GET') {
      final obj = bucket[key];
      if (obj == null) {
        req.response
          ..statusCode = 404
          ..write('<Error><Code>NoSuchKey</Code><Message>Missing</Message></Error>');
      } else {
        req.response
          ..statusCode = 200
          ..headers.set('content-length', '${obj.length}')
          ..add(obj);
      }
      await req.response.close();
      return;
    }

    // PUT /bucket/key (CopyObject or PutObject)
    if (req.method == 'PUT') {
      final copySource = req.headers.value('x-amz-copy-source');
      if (copySource != null) {
        lastCopySource = copySource;
        final decoded = Uri.decodeFull(copySource);
        final trimmed = decoded.startsWith('/') ? decoded.substring(1) : decoded;
        final slash = trimmed.indexOf('/');
        final srcBucket = trimmed.substring(0, slash);
        final srcKey = trimmed.substring(slash + 1);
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
      final bytes = await _readBody(req);
      bucket[key] = bytes;
      req.response
        ..statusCode = 200
        ..headers.set('etag', '"put-etag"');
      await req.response.close();
      return;
    }

    // DELETE /bucket/key
    if (req.method == 'DELETE') {
      bucket.remove(key);
      req.response.statusCode = 204;
      await req.response.close();
      return;
    }

    req.response.statusCode = 400;
    await req.response.close();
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

class _AllowLoopbackHttpOverrides extends HttpOverrides {}
