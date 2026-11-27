import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/native/api.dart';
import 'package:winssh/native/mock/mock_files_memory.dart';
import 'package:winssh/native/mock/mock_native.dart';
import 'package:winssh/native/mock/mock_session.dart';
import 'package:winssh/native/mock/mock_sftp.dart';
import 'package:winssh/native/mock/mock_store.dart';

/// mock 引擎边界行为（§3.5 契约）：状态机 / TOFU / 认证 / 回声 shell /
/// SFTP 错误码 / 传输并发与节流 / KV 无秘密（DoD）。
Future<void> waitUntil(
  bool Function() cond, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final end = DateTime.now().add(timeout);
  while (!cond()) {
    if (DateTime.now().isAfter(end)) {
      fail('condition not met within $timeout');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SSH session state machine', () {
    test('unknown host → trust → auth fail → auth ok → shell → exit',
        () async {
      final api = MockNativeApi(fileStore: MemoryFileStore());
      final s = await api.ssh.connect(const ConnectOptions(
        host: 'demo.example.com',
        port: 22,
        username: 'deploy',
      ));
      final states = <SessionState>[];
      final reasons = <String?>[];
      final auths = <AuthEvent>[];
      HostKeyEvent? hk;
      final data = StringBuffer();
      int? exitCode;
      s.onState.listen((e) {
        states.add(e.state);
        reasons.add(e.reason);
      });
      s.onHostKey.listen((e) => hk = e);
      s.onAuth.listen(auths.add);
      s.onData.listen(data.write);
      s.onExit.listen((c) => exitCode = c);

      await waitUntil(() => states.contains(SessionState.hostkey));
      expect(hk, isNotNull);
      expect(hk!.status, HostKeyStatus.unknown);
      expect(hk!.fingerprintSha256, startsWith('SHA256:'));

      await s.respondHostKey(true);
      await waitUntil(() => states.contains(SessionState.auth));
      expect(await api.trustedHosts.list(), hasLength(1));

      // 空密码 → 失败原因内联（§5.3），状态留在 auth。
      await s.authPassword('');
      await waitUntil(() => auths.any((a) => a.failure != null));
      expect(auths.last.failure, '密码错误');
      expect(states.last, SessionState.auth);

      await s.authPassword('secret');
      await waitUntil(() => states.contains(SessionState.ready));

      await s.openShell(80, 24);
      await waitUntil(() => data.toString().contains('deploy@demo:~\$'));
      s.write('whoami\r');
      await waitUntil(() => data.toString().contains('deploy\r\n'));
      expect(await s.backlog(), contains('deploy@demo:~\$'));
      expect(await s.probe(), isTrue);

      s.write('exit\r');
      await waitUntil(() => states.contains(SessionState.disconnected));
      expect(exitCode, 0);
      expect(reasons.last, 'exit');
      s.dispose();
    });

    test('rejecting host key fails the session', () async {
      final api = MockNativeApi(fileStore: MemoryFileStore());
      final s = await api.ssh.connect(const ConnectOptions(
        host: 'new.example.com',
        port: 22,
        username: 'deploy',
      ));
      final changes = <SessionStateChange>[];
      s.onState.listen(changes.add);
      await waitUntil(() => changes.any((c) => c.state == SessionState.hostkey));
      await s.respondHostKey(false);
      await waitUntil(() => changes.any((c) => c.state == SessionState.failed));
      expect(changes.last.reason, 'hostkey-rejected');
      expect(await api.trustedHosts.list(), isEmpty);
      s.dispose();
    });

    test('fingerprint mismatch raises changed warning (§6.4 high risk)',
        () async {
      final store = MockStore();
      store.recordTrust('changed.example.com', 22, 'ED25519', 'SHA256:old');
      final s = MockSshSession(
        store,
        const ConnectOptions(
          host: 'changed.example.com',
          port: 22,
          username: 'deploy',
        ),
        's1',
      );
      HostKeyEvent? hk;
      s.onHostKey.listen((e) => hk = e);
      await waitUntil(() => hk != null);
      expect(hk!.status, HostKeyStatus.changed);
      expect(hk!.fingerprintSha256, isNot('SHA256:old'));

      await s.respondHostKey(true);
      await waitUntil(
        () => store.trustedFor('changed.example.com', 22)!.fingerprint !=
            'SHA256:old',
      );
      s.dispose();
    });

    test('user otp drives keyboard-interactive (§5.3)', () async {
      final api = MockNativeApi(fileStore: MemoryFileStore());
      final s = await api.ssh.connect(const ConnectOptions(
        host: 'otp.example.com',
        port: 22,
        username: 'otp',
      ));
      final states = <SessionState>[];
      final auths = <AuthEvent>[];
      InteractiveEvent? iv;
      s.onState.listen((e) => states.add(e.state));
      s.onAuth.listen(auths.add);
      s.onInteractive.listen((e) => iv = e);
      await waitUntil(() => states.contains(SessionState.hostkey));
      await s.respondHostKey(true);
      await waitUntil(() => iv != null);
      expect(iv!.prompts, hasLength(1));
      expect(iv!.prompts.first.echo, isTrue);

      await s.respondInteractive(['abc']);
      await waitUntil(() => auths.any((a) => a.failure != null));
      expect(auths.last.failure, '验证码错误');

      await s.respondInteractive(['123456']);
      await waitUntil(() => states.contains(SessionState.ready));
      s.dispose();
    });

    test('key auth: wrong passphrase fails, valid key passes', () async {
      final api = MockNativeApi(fileStore: MemoryFileStore());
      final s = await api.ssh.connect(const ConnectOptions(
        host: 'key.example.com',
        port: 22,
        username: 'deploy',
      ));
      final states = <SessionState>[];
      final auths = <AuthEvent>[];
      s.onState.listen((e) => states.add(e.state));
      s.onAuth.listen(auths.add);
      await waitUntil(() => states.contains(SessionState.hostkey));
      await s.respondHostKey(true);
      await waitUntil(() => states.contains(SessionState.auth));

      await s.authKey('-----BEGIN OPENSSH PRIVATE KEY-----',
          passphrase: 'wrong');
      await waitUntil(() => auths.any((a) => a.failure != null));
      expect(auths.last.failure, '口令错误');

      await s.authKey('-----BEGIN OPENSSH PRIVATE KEY-----');
      await waitUntil(() => states.contains(SessionState.ready));
      s.dispose();
    });

    test('reconnect keeps backlog (§5.4)', () async {
      final api = MockNativeApi(fileStore: MemoryFileStore());
      final s = await api.ssh.connect(const ConnectOptions(
        host: 'demo.example.com',
        port: 22,
        username: 'deploy',
      ));
      final states = <SessionState>[];
      final data = StringBuffer();
      s.onState.listen((e) => states.add(e.state));
      s.onData.listen(data.write);
      await waitUntil(() => states.contains(SessionState.hostkey));
      await s.respondHostKey(true);
      await waitUntil(() => states.contains(SessionState.auth));
      await s.authPassword('x');
      await waitUntil(() => states.contains(SessionState.ready));
      await s.openShell(80, 24);
      await waitUntil(() => data.toString().contains('deploy@demo'));
      final before = await s.backlog();
      expect(before, isNotEmpty);

      await s.reconnect();
      // 已信任主机：重连直达 auth；旧输出不清空。
      await waitUntil(
        () => states.where((x) => x == SessionState.auth).length >= 2,
      );
      expect(await s.backlog(), before);

      await s.authPassword('x');
      await waitUntil(
        () => states.where((x) => x == SessionState.ready).length >= 2,
      );
      s.dispose();
    });
  });

  group('SFTP mock filesystem', () {
    test('list / stat / mkdir / rename / remove and error codes', () async {
      final api = MockNativeApi(fileStore: MemoryFileStore());
      final s = await api.ssh.connect(const ConnectOptions(
        host: 'demo.example.com',
        port: 22,
        username: 'deploy',
      ));
      final ch = await api.sftp.open(s.id);

      expect(await ch.realPath('.'), '/home/deploy');
      final home = await ch.list('/home/deploy');
      // 目录在前（§5.5）。
      expect(home.first.kind, RemoteEntryKind.dir);
      final appDir = await ch.list('/home/deploy/app');
      final current = appDir.firstWhere((e) => e.name == 'current');
      expect(current.kind, RemoteEntryKind.link);
      expect(current.linkTarget, 'releases/42');

      final env = await ch.stat('/home/deploy/app/.env');
      expect(env.size, 2150);
      expect(env.mode, 0x180);

      await ch.mkdir('/home/deploy/newdir');
      expect(
        (await ch.list('/home/deploy')).any((e) => e.name == 'newdir'),
        isTrue,
      );
      await ch.rename('/home/deploy/newdir', '/home/deploy/renamed');
      expect(
        (await ch.list('/home/deploy')).any((e) => e.name == 'renamed'),
        isTrue,
      );
      await ch.removeDir('/home/deploy/renamed', recursive: false);

      expect(
        () => ch.list('/nope'),
        throwsA(isA<SftpError>().having((e) => e.code, 'code', 'ENOENT')),
      );
      expect(
        () => ch.list('/root'),
        throwsA(isA<SftpError>().having((e) => e.code, 'code', 'EACCES')),
      );
      expect(
        () => ch.removeDir('/home/deploy/app', recursive: false),
        throwsA(isA<SftpError>().having((e) => e.code, 'code', 'ENOTEMPTY')),
      );
      ch.close();
      s.dispose();
    });
  });

  group('transfers mock engine', () {
    test('max 2 parallel per session, queue promotes on cancel (§5.6)',
        () async {
      final api = MockNativeApi(fileStore: MemoryFileStore());
      final s = await api.ssh.connect(const ConnectOptions(
        host: 'demo.example.com',
        port: 22,
        username: 'deploy',
      ));
      final events = <TransferProgress>[];
      api.transfers.onProgress.listen(events.add);

      Future<String> dl(String name) => api.transfers.download(
            s.id,
            '/home/deploy/app/$name',
            '/downloads/h1/$name',
          );
      final a = await dl('deploy.log');
      final b = await dl('config.yml');
      final c = await dl('README.md');

      await waitUntil(() {
        final list = events;
        TransferState? st(String id) =>
            list.lastWhere((p) => p.id == id).state;
        return st(a) == TransferState.running &&
            st(b) == TransferState.running &&
            st(c) == TransferState.queued;
      });

      api.transfers.cancel(a);
      await waitUntil(
        () => events.lastWhere((p) => p.id == c).state == TransferState.running,
      );
      expect(
        events.lastWhere((p) => p.id == a).state,
        TransferState.cancelled,
      );

      // 余下两个跑完：16 步 × 250ms ≈ 4s。
      await waitUntil(
        () =>
            events.lastWhere((p) => p.id == b).state == TransferState.done &&
            events.lastWhere((p) => p.id == c).state == TransferState.done,
        timeout: const Duration(seconds: 10),
      );
      final files = await api.fileStore.listDownloads();
      expect(files.map((f) => f.name), containsAll(['config.yml', 'README.md']));

      api.transfers.clearFinished();
      expect(await api.transfers.list(), isEmpty);
      s.dispose();
    });
  });

  group('KV hygiene (DoD: no secrets outside SQLite)', () {
    test('only allowlisted non-secret settings persist', () async {
      SharedPreferences.setMockInitialValues({});
      final api = await MockNativeApi.create(fileStore: MemoryFileStore());
      await api.settings.set('ui.theme', 'dark');
      await api.settings.set('app.prompt_hosts', '["h1"]');
      await api.hosts.create(const HostRow(
        id: '',
        user: 'deploy',
        hostname: 'secret.example.com',
        password: 'hunter2',
      ));
      await api.credentials.importKey(
        'k',
        '-----BEGIN OPENSSH PRIVATE KEY-----\nabc\n'
            '-----END OPENSSH PRIVATE KEY-----',
      );

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('mock.settings.ui.theme'), 'dark');
      expect(prefs.containsKey('mock.settings.app.prompt_hosts'), isFalse);
      for (final key in prefs.getKeys()) {
        expect(key, startsWith('mock.settings.'));
        final v = prefs.getString(key) ?? '';
        expect(v.contains('PRIVATE KEY'), isFalse, reason: key);
        expect(v.contains('hunter2'), isFalse, reason: key);
      }
    });
  });

  group('backup integrity (§6.5: never fabricate .wspbak)', () {
    test('mock backup explicitly unavailable', () async {
      final api = MockNativeApi(fileStore: MemoryFileStore());
      expect(
        api.backup.export,
        throwsA(isA<NativeUnavailableException>()),
      );
      expect(
        () => api.backup.inspect('/tmp/x.wspbak'),
        throwsA(isA<NativeUnavailableException>()),
      );
      expect(
        () => api.backup.restore('/tmp/x.wspbak'),
        throwsA(isA<NativeUnavailableException>()),
      );
    });
  });
}