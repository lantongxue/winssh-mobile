import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:winssh/updater/semver.dart';
import 'package:winssh/updater/update_models.dart';
import 'package:winssh/updater/update_service.dart';

void main() {
  group('AppVersion semver', () {
    AppVersion parse(String raw) => AppVersion.parse(raw)!;

    test('parses plain, v-prefixed, prerelease and +build metadata', () {
      final plain = parse('v0.0.6');
      expect(plain.toString(), '0.0.6');
      expect(plain.isPrerelease, isFalse);

      final withBuild = parse('1.0.0+12');
      expect(withBuild.toString(), '1.0.0');
      expect(withBuild.isPrerelease, isFalse);

      final dev = parse('0.0.5-dev.abc1234');
      expect(dev.isPrerelease, isTrue);
      expect(dev.toString(), '0.0.5-dev.abc1234');
    });

    test('rejects malformed versions', () {
      expect(AppVersion.parse(''), isNull);
      expect(AppVersion.parse('0.1'), isNull);
      expect(AppVersion.parse('abc'), isNull);
      expect(AppVersion.parse('0.0.6.1'), isNull);
      expect(AppVersion.parse('1.0.0-'), isNull);
      expect(AppVersion.parse('1.0.0-alpha..1'), isNull);
    });

    test('numeric parts compare numerically', () {
      expect(parse('0.0.10') > parse('0.0.9'), isTrue);
      expect(parse('1.0.0') > parse('0.9.9'), isTrue);
      expect(parse('0.0.5').compareTo(parse('0.0.5')), 0);
      expect(parse('1.0.0+2').compareTo(parse('1.0.0+1')), 0);
    });

    test('release is greater than its prereleases', () {
      expect(parse('0.1.0-beta.1') < parse('0.1.0'), isTrue);
      expect(parse('0.1.0') > parse('0.1.0-beta.1'), isTrue);
    });

    test('prerelease segments follow SemVer 2.0.0 rules', () {
      expect(parse('0.1.0-beta.2') > parse('0.1.0-beta.1'), isTrue);
      expect(parse('0.1.0-beta') < parse('0.1.0-beta.1'), isTrue);
      expect(parse('0.1.0-alpha') < parse('0.1.0-beta'), isTrue);
      expect(parse('0.1.0-beta.10') > parse('0.1.0-beta.9'), isTrue);
      expect(parse('0.1.0-rc.1') > parse('0.1.0-beta.9'), isTrue);
      expect(parse('0.1.0-1') < parse('0.1.0-alpha'), isTrue);
    });
  });

  group('UpdatePreferences', () {
    test('defaults enable auto check and skip nothing', () {
      const prefs = UpdatePreferences();
      expect(prefs.autoCheckUpdates, isTrue);
      expect(prefs.skippedVersion, isEmpty);
    });

    test('round trips through JSON', () {
      const prefs = UpdatePreferences(
        autoCheckUpdates: false,
        skippedVersion: '0.0.6',
      );
      expect(UpdatePreferences.decode(prefs.encode()), prefs);
    });

    test('empty or malformed JSON falls back to defaults', () {
      expect(UpdatePreferences.decode(null), UpdatePreferences.defaults);
      expect(UpdatePreferences.decode(''), UpdatePreferences.defaults);
      expect(UpdatePreferences.decode('not json'), UpdatePreferences.defaults);
      expect(UpdatePreferences.decode('[]'), UpdatePreferences.defaults);
    });

    test('missing fields keep their defaults and strip leading v', () {
      final p1 = UpdatePreferences.decode('{"skipped_version":"v0.0.6"}');
      expect(p1.autoCheckUpdates, isTrue);
      expect(p1.skippedVersion, '0.0.6');

      final p2 = UpdatePreferences.decode('{"auto_check_updates":false}');
      expect(p2.autoCheckUpdates, isFalse);
      expect(p2.skippedVersion, '');
    });
  });

  group('ReleaseAsset & pickAsset', () {
    ReleaseAsset apk(String name, {String kind = 'apk'}) => ReleaseAsset(
      kind: kind,
      name: name,
      url: 'https://example.invalid/$name',
      size: 1024,
      sha256: 'a' * 64,
    );

    test('normalizes optional sha256: prefix from GitHub digest', () {
      final a = ReleaseAsset.fromJson({
        'kind': 'apk',
        'name': 'winssh-v0.0.2-arm64-v8a.apk',
        'url': 'https://example.invalid/app.apk',
        'size': 42,
        'sha256': 'SHA256:ABCDEF1234',
      });
      expect(a.sha256, 'abcdef1234');
      expect(a.signatureUrl, '');
    });

    test('Android picks highest-priority matching ABI over universal', () {
      final assets = [
        apk('winssh-v0.0.2-universal.apk', kind: 'apk-universal'),
        apk('winssh-v0.0.2-armeabi-v7a.apk'),
        apk('winssh-v0.0.2-arm64-v8a.apk'),
        apk('winssh-v0.0.2-x86_64.apk'),
      ];
      final picked = UpdateService.pickAsset(
        assets,
        os: 'android',
        arch: 'arm64',
        supportedAbis: const ['arm64-v8a', 'armeabi-v7a'],
      );
      expect(picked?.name, 'winssh-v0.0.2-arm64-v8a.apk');

      final pickedArm32 = UpdateService.pickAsset(
        assets,
        os: 'android',
        arch: 'armv7',
        supportedAbis: const ['armeabi-v7a'],
      );
      expect(pickedArm32?.name, 'winssh-v0.0.2-armeabi-v7a.apk');

      final pickedX64 = UpdateService.pickAsset(
        assets,
        os: 'android',
        arch: 'x64',
        supportedAbis: const ['x86_64'],
      );
      expect(pickedX64?.name, 'winssh-v0.0.2-x86_64.apk');
    });

    test('Android falls back to universal when exact ABI is absent', () {
      final assets = [
        apk('winssh-v0.0.2-x86_64.apk'),
        apk('winssh-v0.0.2-universal.apk', kind: 'apk-universal'),
      ];
      final picked = UpdateService.pickAsset(
        assets,
        os: 'android',
        arch: 'arm64',
        supportedAbis: const ['arm64-v8a'],
      );
      expect(picked?.name, 'winssh-v0.0.2-universal.apk');
    });

    test('Android never picks incompatible ABI when no universal exists', () {
      final assets = [apk('winssh-v0.0.2-x86_64.apk')];
      final picked = UpdateService.pickAsset(
        assets,
        os: 'android',
        arch: 'arm64',
        supportedAbis: const ['arm64-v8a'],
      );
      expect(picked, isNull);
    });

    test('Android accepts pre-filtered generic apk asset from server', () {
      final assets = [apk('winssh-v0.0.2.apk', kind: 'apk')];
      final picked = UpdateService.pickAsset(
        assets,
        os: 'android',
        arch: 'arm64',
        supportedAbis: const ['arm64-v8a'],
      );
      expect(picked?.name, 'winssh-v0.0.2.apk');
    });

    test('iOS ignores APK assets and only picks appstore/testflight', () {
      final apkOnly = [apk('winssh-v0.0.2-arm64-v8a.apk')];
      expect(
        UpdateService.pickAsset(apkOnly, os: 'ios', arch: 'arm64'),
        isNull,
      );

      final withStore = [
        ...apkOnly,
        const ReleaseAsset(
          kind: 'appstore',
          name: 'App Store',
          url: 'https://apps.apple.com/app/id123456',
          size: 0,
        ),
      ];
      expect(
        UpdateService.pickAsset(withStore, os: 'ios', arch: 'arm64')?.kind,
        'appstore',
      );
    });
  });

  group('UpdateService HTTP check & download', () {
    late HttpServer server;
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('updater_svc_test_');
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    });

    tearDown(() async {
      await server.close(force: true);
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    String url(String path) => 'http://127.0.0.1:${server.port}$path';

    test('sends version/os/arch query params and parses update payload', () async {
      Uri? capturedUri;
      String? capturedUa;
      server.listen((req) async {
        capturedUri = req.uri;
        capturedUa = req.headers.value(HttpHeaders.userAgentHeader);
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'update_available': true,
              'current': '0.0.1',
              'latest': 'v0.0.2',
              'notes': '## v0.0.2\n- Added auto updater',
              'published_at': '2026-12-24T08:00:00Z',
              'release_url':
                  'https://github.com/lantongxue/winssh-mobile/releases/tag/v0.0.2',
              'assets': [
                {
                  'kind': 'apk',
                  'name': 'winssh-v0.0.2-arm64-v8a.apk',
                  'url': url('/dl/app.apk'),
                  'size': 2048,
                  'sha256': 'sha256:${'ab' * 32}',
                },
              ],
            }),
          );
        await req.response.close();
      });

      final svc = UpdateService(
        endpoint: url('/api/v1/mobile/update'),
        updatesRootOverride: '${tempDir.path}/updates',
      );
      const info = AppRuntimeInfo(
        version: '0.0.1',
        os: 'android',
        arch: 'arm64',
        supportedAbis: ['arm64-v8a', 'armeabi-v7a'],
      );
      final update = await svc.checkUpdate(info);

      expect(capturedUri?.path, '/api/v1/mobile/update');
      expect(capturedUri?.queryParameters, {
        'version': '0.0.1',
        'os': 'android',
        'arch': 'arm64',
      });
      expect(capturedUa, 'winssh-mobile/0.0.1');
      expect(update, isNotNull);
      expect(update!.version, '0.0.2');
      expect(update.asset?.name, 'winssh-v0.0.2-arm64-v8a.apk');
      expect(update.asset?.sha256, 'ab' * 32);
    });

    test('defensively ignores server response when latest <= current', () async {
      server.listen((req) async {
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'update_available': true,
              'latest': '0.0.1',
              'notes': '',
              'published_at': '',
              'release_url': 'https://example.invalid',
              'assets': [],
            }),
          );
        await req.response.close();
      });

      final svc = UpdateService(endpoint: url('/api/v1/mobile/update'));
      final update = await svc.checkUpdate(
        const AppRuntimeInfo(version: '0.0.2', os: 'android', arch: 'arm64'),
      );
      expect(update, isNull);
    });

    test('skips prerelease on auto-check, allows on manual check', () async {
      var hits = 0;
      server.listen((req) async {
        hits++;
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'update_available': true,
              'latest': '0.1.0',
              'notes': 'Stable release',
              'published_at': '',
              'release_url': 'https://example.invalid/v0.1.0',
              'assets': [],
            }),
          );
        await req.response.close();
      });

      final svc = UpdateService(endpoint: url('/api/v1/mobile/update'));
      const devInfo = AppRuntimeInfo(
        version: '0.1.0-dev.1234',
        os: 'android',
        arch: 'arm64',
      );
      expect(UpdateService.isCheckable(devInfo.version), isFalse);
      expect(await svc.checkUpdate(devInfo, skipPrerelease: true), isNull);
      expect(hits, 0);

      final manual = await svc.checkUpdate(devInfo, skipPrerelease: false);
      expect(hits, 1);
      expect(manual?.version, '0.1.0');
    });

    test('surfaces server error message on non-2xx HTTP status', () async {
      server.listen((req) async {
        req.response
          ..statusCode = 400
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'message': 'invalid or missing os'}));
        await req.response.close();
      });

      final svc = UpdateService(endpoint: url('/api/v1/mobile/update'));
      await expectLater(
        svc.checkUpdate(
          const AppRuntimeInfo(version: '0.0.1', os: 'android', arch: 'arm64'),
        ),
        throwsA(
          isA<UpdateException>().having(
            (e) => e.message,
            'message',
            contains('invalid or missing os'),
          ),
        ),
      );
    });

    test('streams APK, verifies SHA-256, reuses cached APK, cleans old versions', () async {
      final payload = List<int>.generate(64 * 1024, (i) => i % 251);
      final expectedHash = sha256.convert(payload).toString();
      var downloadHits = 0;

      server.listen((req) async {
        downloadHits++;
        req.response
          ..statusCode = 200
          ..contentLength = payload.length
          ..add(payload);
        await req.response.close();
      });

      final updatesRoot = '${tempDir.path}/updates';
      final oldDir = Directory('$updatesRoot/0.0.1')..createSync(recursive: true);
      File('${oldDir.path}/old.apk').writeAsStringSync('stale');

      final svc = UpdateService(
        endpoint: url('/api/v1/mobile/update'),
        updatesRootOverride: updatesRoot,
      );
      final update = AvailableUpdate(
        version: '0.0.2',
        notes: 'Release notes',
        publishedAt: '2026-12-24T08:00:00Z',
        releaseUrl: 'https://example.invalid/v0.0.2',
        asset: ReleaseAsset(
          kind: 'apk',
          name: 'winssh-v0.0.2-arm64-v8a.apk',
          url: url('/dl/winssh-v0.0.2-arm64-v8a.apk'),
          size: payload.length,
          sha256: expectedHash,
        ),
      );

      final phases = <UpdatePhase>[];
      final path1 = await svc.downloadAndVerify(
        update,
        currentVersion: '0.0.1',
        onState: (s) => phases.add(s.phase),
      );

      expect(File(path1).existsSync(), isTrue);
      expect(File('$path1.part').existsSync(), isFalse);
      expect(phases, containsAllInOrder([
        UpdatePhase.downloading,
        UpdatePhase.verifying,
        UpdatePhase.ready,
      ]));
      expect(downloadHits, 1);

      // 第二次调用应直接校验并复用本地包，不再发起网络下载。
      final path2 = await svc.downloadAndVerify(
        update,
        currentVersion: '0.0.1',
        onState: (_) {},
      );
      expect(path2, path1);
      expect(downloadHits, 1);

      // 给异步清理旧版本留一个微任务窗口。
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(oldDir.existsSync(), isFalse);
    });

    test('rejects tampered payload on SHA-256 mismatch and deletes .part', () async {
      final payload = utf8.encode('tampered apk content');
      server.listen((req) async {
        req.response
          ..statusCode = 200
          ..contentLength = payload.length
          ..add(payload);
        await req.response.close();
      });

      final updatesRoot = '${tempDir.path}/updates';
      final svc = UpdateService(updatesRootOverride: updatesRoot);
      final update = AvailableUpdate(
        version: '0.0.2',
        notes: '',
        publishedAt: '',
        releaseUrl: 'https://example.invalid',
        asset: ReleaseAsset(
          kind: 'apk',
          name: 'winssh-v0.0.2-arm64-v8a.apk',
          url: url('/dl/tampered.apk'),
          size: payload.length,
          sha256: '0' * 64,
        ),
      );

      await expectLater(
        svc.downloadAndVerify(
          update,
          currentVersion: '0.0.1',
          onState: (_) {},
        ),
        throwsA(
          isA<UpdateException>().having(
            (e) => e.message,
            'message',
            contains('SHA-256 mismatch'),
          ),
        ),
      );

      final dir = Directory('$updatesRoot/0.0.2');
      expect(dir.listSync(), isEmpty);
    });

    test('refuses auto download when SHA-256 checksum is missing', () async {
      final svc = UpdateService(updatesRootOverride: '${tempDir.path}/updates');
      final update = AvailableUpdate(
        version: '0.0.2',
        notes: '',
        publishedAt: '',
        releaseUrl: 'https://example.invalid',
        asset: ReleaseAsset(
          kind: 'apk',
          name: 'winssh-v0.0.2-arm64-v8a.apk',
          url: url('/dl/app.apk'),
          size: 100,
          sha256: '',
        ),
      );

      await expectLater(
        svc.downloadAndVerify(
          update,
          currentVersion: '0.0.1',
          onState: (_) {},
        ),
        throwsA(
          isA<UpdateManualException>().having(
            (e) => e.reason,
            'reason',
            UpdateManualReason.missingChecksum,
          ),
        ),
      );
    });
  });
}
