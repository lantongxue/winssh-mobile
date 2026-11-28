/// 真实协议层集成测试（design §12）：对本地 Docker sshd 跑通
/// TOFU / 密码与私钥认证 / shell / SFTP / 传输 / 断线。
///
/// 夹具与启动方式见 `test/fixtures/ssh/README.md`：
/// ```bash
/// docker build -t winssh-sshd-test test/fixtures/ssh
/// docker run -d --rm --name winssh-sshd-test -p 127.0.0.1:2222:22 winssh-sshd-test
/// WINSSH_SSH_TEST_HOST=127.0.0.1 WINSSH_SSH_TEST_PORT=2222 \
///   flutter test test/ssh_integration_test.dart
/// ```
/// 未设置 `WINSSH_SSH_TEST_HOST` 时整组自动跳过（CI 默认不受影响）。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:winssh/db/database.dart';
import 'package:winssh/db/repositories.dart';
import 'package:winssh/db/rows.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/sftp/dart_sftp_channel.dart';
import 'package:winssh/engine/ssh/dart_ssh_api.dart';
import 'package:winssh/engine/ssh/dart_ssh_session.dart';
import 'package:winssh/engine/transfers/dart_transfers_api.dart';

// ── 夹具配置（全部可用环境变量覆盖）────────────────────────────

final String _host = Platform.environment['WINSSH_SSH_TEST_HOST'] ?? '';
final int _port =
    int.tryParse(Platform.environment['WINSSH_SSH_TEST_PORT'] ?? '') ?? 2222;
final String _user =
    Platform.environment['WINSSH_SSH_TEST_USER'] ?? 'tester';
final String _password =
    Platform.environment['WINSSH_SSH_TEST_PASSWORD'] ?? 'testpass123';

const String _keyDir = 'test/fixtures/ssh';
const String _keyPassphrase = 'test-passphrase';

final String _keyPem = _readFixture('$_keyDir/id_ed25519');
final String _encKeyPem = _readFixture('$_keyDir/id_ed25519_enc');

String _readFixture(String path) {
  try {
    return File(path).readAsStringSync();
  } catch (_) {
    return '';
  }
}

bool get _enabled =>
    _host.isNotEmpty && _keyPem.isNotEmpty && _encKeyPem.isNotEmpty;

const String _dir = '/home/tester/winssh_it';
const int _chunkBytes = 768 * 1024; // 与 UI 上传分块一致

void main() {
  group(
    '真实 sshd 集成（Docker 夹具）',
    skip: _enabled
        ? false
        : '未设置 WINSSH_SSH_TEST_HOST 或缺少 test/fixtures/ssh 密钥，跳过',
    () {
      late DatabaseService db;
      late DartSshApi ssh;

      setUp(() {
        db = DatabaseService.openInMemory();
        ssh = DartSshApi(db);
      });

      tearDown(() {
        db.close();
      });

      // ── TOFU / 主机密钥（§6.4）────────────────────────────────

      test('TOFU：未知主机拒绝则不落库，信任后写入 ssh-ed25519 指纹', () async {
        final reject = await _connect(ssh, autoTrust: false);
        await reject.waitUntil(
          () => reject.hostKeys.isNotEmpty,
          '主机密钥弹窗事件',
        );
        final event = reject.hostKeys.single;
        expect(event.status, HostKeyStatus.unknown);
        expect(event.keyType, 'ssh-ed25519');
        // 与 `ssh-keygen -lf` / 桌面端一致：SHA256: + 43 位无填充 base64。
        expect(
          RegExp(r'^SHA256:[A-Za-z0-9+/]{43}$').hasMatch(
            event.fingerprintSha256,
          ),
          isTrue,
          reason: '指纹格式应为 SHA256:<base64 无填充>',
        );
        await reject.session.respondHostKey(false);
        await reject.waitState(SessionState.failed, reason: 'hostkey-rejected');

        final repo = TrustedHostRepository(db.db);
        expect(repo.findByHost(_host, _port), isNull, reason: '拒绝不得落库');
        expect(await reject.session.probe(), isFalse);
        reject.session.dispose();

        final trust = await _connect(ssh, password: _password);
        await trust.waitState(SessionState.ready);
        final row = repo.findByHost(_host, _port)!;
        expect(row.fingerprint, event.fingerprintSha256);
        expect(row.keyType, 'ssh-ed25519');
      });

      test('TOFU：主机密钥变更标记 changed，确认后替换指纹', () async {
        final repo = TrustedHostRepository(db.db);
        const bogus = 'SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA';
        repo.insert(
          TrustedHostRow(
            id: 'th-bogus',
            hostname: _host,
            port: _port,
            keyType: 'ssh-ed25519',
            fingerprint: bogus,
            createdAt: '2020-01-01 00:00:00',
            lastSeen: '2020-01-01 00:00:00',
          ),
        );

        final h = await _connect(ssh, password: _password);
        await h.waitState(SessionState.ready);
        expect(h.hostKeys.single.status, HostKeyStatus.changed);
        final row = repo.findByHost(_host, _port)!;
        expect(row.fingerprint, isNot(bogus));
        expect(row.fingerprint, h.hostKeys.single.fingerprintSha256);
        expect(row.lastSeen, isNot('2020-01-01 00:00:00'));
      });

      // ── 认证（§5.3）────────────────────────────────────────────

      test('密码认证：保存口令直接 ready，认证成功刷新 last_seen', () async {
        final repo = TrustedHostRepository(db.db);
        final h = await _connect(ssh, password: _password);
        await h.waitState(SessionState.ready);
        expect(h.hostKeys.single.status, HostKeyStatus.unknown);

        db.db.execute(
          'UPDATE trusted_hosts SET last_seen = ? WHERE hostname = ? AND port = ?',
          ['2020-01-01 00:00:00', _host, _port],
        );

        final h2 = await _connect(ssh, password: _password);
        await h2.waitState(SessionState.ready);
        expect(h2.hostKeys, isEmpty, reason: '已信任主机重连静默通过');
        final row = repo.findByHost(_host, _port)!;
        expect(row.lastSeen, isNot('2020-01-01 00:00:00'));
        expect(
          DateTime.parse(row.lastSeen.replaceFirst(' ', 'T')).year,
          greaterThanOrEqualTo(2024),
        );
      });

      test('密码认证：错误口令进认证卡片，重提口令内部重连成功', () async {
        final h = await _connect(ssh, password: 'wrong-password');
        await h.waitState(SessionState.auth);
        await h.waitUntil(
          () => h.auths.any((a) => a.failure == '密码错误'),
          '「密码错误」认证事件',
        );
        final hostKeysBefore = h.hostKeys.length;

        // 「仅 SFTP」直连会在认证卡片期间就发起 open：应等待内部重连成功，
        // 而不是拿旧连接的失败草草报错。
        final opening = h.session.openSftpClient();
        await h.session.authPassword(_password);
        await h.waitState(SessionState.ready);
        final raw = await opening;
        final channel = DartSftpChannel(raw);
        addTearDown(channel.close);
        expect(await channel.realPath('.'), '/home/tester');
        expect(h.hostKeys.length, hostKeysBefore, reason: '已信任，重连不再弹密钥');
        expect(h.auths.last.failure, isNull, reason: '重连后认证事件清除失败原因');
      });

      test('私钥认证：明文 / 加密口令 / 错口令后重提正确口令', () async {
        // 明文私钥。
        final plain = await _connect(ssh, keyPem: _keyPem);
        await plain.waitState(SessionState.ready);

        // 加密私钥 + 正确口令（同一库里主机已信任）。
        final enc = await _connect(
          ssh,
          keyPem: _encKeyPem,
          keyPassphrase: _keyPassphrase,
        );
        await enc.waitState(SessionState.ready);
        expect(enc.hostKeys, isEmpty);

        // 加密私钥 + 错误口令：认证卡片提示「口令错误」。
        final wrong = await _connect(
          ssh,
          keyPem: _encKeyPem,
          keyPassphrase: 'wrong-passphrase',
        );
        await wrong.waitState(SessionState.auth);
        await wrong.waitUntil(
          () => wrong.auths.any((a) => a.failure == '口令错误'),
          '「口令错误」认证事件',
        );
        final hostKeysBefore = wrong.hostKeys.length;
        await wrong.session.authKey(_encKeyPem, passphrase: _keyPassphrase);
        await wrong.waitState(SessionState.ready);
        expect(wrong.hostKeys.length, hostKeysBefore);
      });

      // ── shell / 数据面（§3.4）──────────────────────────────────

      test('shell：输出回传、resize、backlog 回放、退出事件、探活', () async {
        final h = await _connect(ssh, password: _password);
        await h.waitState(SessionState.ready);

        await h.session.openShell(100, 30);
        final marker = 'WINSSH_SHELL_${DateTime.now().microsecondsSinceEpoch}';
        h.session.write('echo $marker\r');
        await h.waitUntil(
          () => h.data.toString().contains(marker),
          'shell 输出 $marker',
        );
        expect(await h.session.backlog(), contains(marker));
        expect(await h.session.probe(), isTrue);

        h.session.resize(120, 40);
        h.session.write('stty size\r');
        await h.waitUntil(
          () => h.data.toString().contains('40 120'),
          'resize 后的 stty size',
        );

        h.session.write('exit\r');
        await h.waitUntil(() => h.exits.isNotEmpty, 'shell 退出事件');
        await h.waitState(SessionState.disconnected, reason: 'exit');
        expect(await h.session.probe(), isFalse);
      });

      // ── SFTP（§5.5）────────────────────────────────────────────

      test('SFTP：realPath / 列表 / 建改删 / 递归删除 / 错误码', () async {
        final h = await _connect(ssh, password: _password);
        await h.waitState(SessionState.ready);

        final raw = await h.session.openSftpClient();
        final channel = DartSftpChannel(raw);
        addTearDown(channel.close);

        expect(await channel.realPath('.'), '/home/tester');

        await _rmdirQuiet(channel, _dir);
        await channel.mkdir(_dir);
        final listed = await channel.list('/home/tester');
        expect(
          listed.any(
            (e) => e.name == 'winssh_it' && e.kind == RemoteEntryKind.dir,
          ),
          isTrue,
        );

        await channel.mkdir('$_dir/sub');
        await channel.rename('$_dir/sub', '$_dir/sub2');
        final stat = await channel.stat('$_dir/sub2');
        expect(stat.kind, RemoteEntryKind.dir);
        expect(stat.mode & 0x1FF, greaterThan(0));

        await expectLater(
          channel.list('/home/tester/no-such-dir'),
          throwsA(
            isA<SftpError>().having((e) => e.code, 'code', 'ENOENT'),
          ),
        );
        await expectLater(
          channel.remove('/home/tester/no-such-file'),
          throwsA(
            isA<SftpError>().having((e) => e.code, 'code', 'ENOENT'),
          ),
        );

        await channel.mkdir('$_dir/sub2/deep');
        await channel.removeDir(_dir, recursive: true);
        final after = await channel.list('/home/tester');
        expect(after.any((e) => e.name == 'winssh_it'), isFalse);
      });

      // ── 传输（§8.2 / §8.3）─────────────────────────────────────

      test('传输：上传→下载往返一致、空文件、取消与重试', () async {
        final h = await _connect(ssh, password: _password);
        await h.waitState(SessionState.ready);

        final staging = Directory.systemTemp.createTempSync('winssh_stage_');
        final local = Directory.systemTemp.createTempSync('winssh_local_');
        addTearDown(() => staging.deleteSync(recursive: true));
        addTearDown(() => local.deleteSync(recursive: true));

        final transfers = DartTransfersApi(
          ssh,
          stagingDir: () async => staging,
        );
        addTearDown(transfers.dispose);

        final raw = await h.session.openSftpClient();
        final channel = DartSftpChannel(raw);
        addTearDown(channel.close);

        // 1MB 确定性内容（跨多个 SFTP 包 / 两个上传分块）。
        final payload = List<int>.generate(
          1024 * 1024,
          (i) => (i * 31 + 7) % 256,
        );
        const remote = '$_dir/roundtrip.bin';
        await _rmdirQuiet(channel, _dir);
        await channel.mkdir(_dir);

        final uploadId = await _uploadBytes(transfers, h.session.id, remote, payload);
        await _waitTransfer(transfers, uploadId, TransferState.done);
        expect((await channel.stat(remote)).size, payload.length);

        final downloadPath = '${local.path}/roundtrip.bin';
        final downloadId = await transfers.download(
          h.session.id,
          remote,
          downloadPath,
        );
        await _waitTransfer(transfers, downloadId, TransferState.done);
        expect(await File(downloadPath).readAsBytes(), payload);

        // 空文件：0 字节也要走完整暂存 → 上传路径。
        const emptyRemote = '$_dir/empty.bin';
        final emptyId = await _uploadBytes(
          transfers,
          h.session.id,
          emptyRemote,
          const [],
        );
        await _waitTransfer(transfers, emptyId, TransferState.done);
        expect((await channel.stat(emptyRemote)).size, 0);

        // 取消：远端造一个 8MB 文件，进入 running 立即取消。
        const bigRemote = '$_dir/big.bin';
        await h.session.openShell(80, 24);
        h.session.write(
          'dd if=/dev/zero of=$bigRemote bs=1M count=8 2>/dev/null; '
          'echo WINSSH_DD_DONE\r',
        );
        await h.waitUntil(
          () => h.data.toString().contains('WINSSH_DD_DONE'),
          '远端大文件生成',
        );
        expect((await channel.stat(bigRemote)).size, 8 * 1024 * 1024);

        final bigLocal = '${local.path}/big.bin';
        final runningId = Completer<String>();
        final sub = transfers.onProgress.listen((p) {
          if (p.remotePath == bigRemote &&
              p.state == TransferState.running &&
              !runningId.isCompleted) {
            runningId.complete(p.id);
            transfers.cancel(p.id);
          }
        });
        addTearDown(sub.cancel);
        final bigId = await transfers.download(
          h.session.id,
          bigRemote,
          bigLocal,
        );
        expect(await runningId.future, bigId);
        await _waitTransfer(transfers, bigId, TransferState.cancelled);
        expect(File(bigLocal).existsSync(), isFalse, reason: '取消不留残文件');

        // 重试：重新排队并完成，内容与远端一致（全零 8MB）。
        await transfers.retry(bigId);
        await _waitTransfer(transfers, bigId, TransferState.done);
        final bigBytes = await File(bigLocal).readAsBytes();
        expect(bigBytes.length, 8 * 1024 * 1024);
        expect(bigBytes.every((b) => b == 0), isTrue);

        await _rmdirQuiet(channel, _dir);
      });

      // ── 断线 / 网络错误（§5.4）────────────────────────────────

      test('断线：用户断开事件、probe 失效；连接拒绝落 failed', () async {
        final h = await _connect(ssh, password: _password);
        await h.waitState(SessionState.ready);
        expect(await h.session.probe(), isTrue);

        h.session.disconnect();
        await h.waitState(SessionState.disconnected, reason: 'user');
        expect(await h.session.probe(), isFalse);

        final refused = await _connect(ssh, password: _password, port: 1);
        await refused.waitUntil(
          () => refused.states.any(
            (s) =>
                s.state == SessionState.failed &&
                (s.reason == '连接被拒绝' || s.reason == '连接超时'),
          ),
          '连接拒绝/超时落 failed',
          timeout: const Duration(seconds: 12),
        );
      });
    },
  );
}

// ── 测试工具 ──────────────────────────────────────────────────

Future<_Harness> _connect(
  DartSshApi api, {
  String password = '',
  String keyPem = '',
  String keyPassphrase = '',
  bool autoTrust = true,
  int port = 0,
}) async {
  final session =
      await api.connect(
            ConnectOptions(
              host: _host,
              port: port == 0 ? _port : port,
              username: _user,
              connectTimeoutMs: 5000,
              keepaliveSecs: 5,
              password: password,
              privateKeyPem: keyPem,
              privateKeyPassphrase: keyPassphrase,
            ),
          )
          as DartSshSession;
  final harness = _Harness.attach(session, autoTrust: autoTrust);
  addTearDown(session.dispose);
  return harness;
}

Future<String> _uploadBytes(
  DartTransfersApi transfers,
  String sessionId,
  String remotePath,
  List<int> bytes,
) async {
  final stage = await transfers.uploadStage(sessionId, remotePath, bytes.length);
  for (var offset = 0; offset < bytes.length; offset += _chunkBytes) {
    final end = (offset + _chunkBytes).clamp(0, bytes.length);
    await transfers.uploadChunk(stage, base64Encode(bytes.sublist(offset, end)));
  }
  return transfers.uploadCommit(stage);
}

Future<TransferProgress> _waitTransfer(
  DartTransfersApi transfers,
  String id,
  TransferState state, {
  Duration timeout = const Duration(seconds: 30),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (true) {
    TransferProgress? current;
    for (final p in await transfers.list()) {
      if (p.id == id) {
        current = p;
        break;
      }
    }
    if (current != null && current.state == state) return current;
    if (current != null &&
        state != TransferState.done &&
        current.state == TransferState.done) {
      return current;
    }
    if (current != null && current.state == TransferState.failed) {
      fail('传输 $id 失败：${current.error}');
    }
    if (DateTime.now().isAfter(deadline)) {
      fail('传输 $id 等待 ${state.name} 超时（当前 ${current?.state.name}）');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<void> _rmdirQuiet(DartSftpChannel channel, String path) async {
  try {
    await channel.removeDir(path, recursive: true);
  } catch (_) {
    // 目录本来就不存在。
  }
}

class _Harness {
  _Harness._(this.session, this._autoTrust) {
    _subs.add(
      session.onHostKey.listen((event) {
        hostKeys.add(event);
        if (_autoTrust) unawaited(session.respondHostKey(true));
      }),
    );
    _subs.add(session.onState.listen(states.add));
    _subs.add(session.onAuth.listen(auths.add));
    _subs.add(session.onData.listen(data.write));
    _subs.add(session.onExit.listen(exits.add));
  }

  static _Harness attach(DartSshSession session, {required bool autoTrust}) =>
      _Harness._(session, autoTrust);

  final DartSshSession session;
  final bool _autoTrust;
  final List<SessionStateChange> states = [];
  final List<HostKeyEvent> hostKeys = [];
  final List<AuthEvent> auths = [];
  final List<int?> exits = [];
  final StringBuffer data = StringBuffer();
  final List<StreamSubscription<dynamic>> _subs = [];

  Future<void> waitUntil(
    bool Function() predicate,
    String describe, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (!predicate()) {
      if (DateTime.now().isAfter(deadline)) {
        final trail = states
            .map((s) => '${s.state.name}${s.reason == null ? '' : '(${s.reason})'}')
            .join(' → ');
        fail('等待「$describe」超时；状态轨迹：$trail');
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  Future<void> waitState(SessionState state, {String? reason}) => waitUntil(
    () => states.any(
      (s) => s.state == state && (reason == null || s.reason == reason),
    ),
    '状态 ${state.name}${reason == null ? '' : '($reason)'}',
  );
}
