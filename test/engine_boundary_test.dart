import 'dart:async';
import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:winssh/native/api.dart';
import 'package:winssh/native/engine/engine_native.dart';
import 'package:winssh/native/engine/mappers.dart';

/// 真实引擎边界测试（M0，§3.5 / §11.1）：宿主 debug dylib 经 frb 走完整
/// Dart 包装层 → Rust 引擎 → winssh-db。协议面（SSH/SFTP/传输）由
/// rust/src/engine/tests/ 的进程内服务器集成测试覆盖；这里验证桥接与
/// 存储/备份口径。dylib 未构建时整组跳过（普通 flutter test 保持绿）。
///
/// 构建：cd rust && cargo build
void main() {
  final dylib = File('rust/target/debug/libwinssh_engine.dylib');
  final missing = !dylib.existsSync();

  group('engine boundary (real Rust engine)', () {
    late EngineNativeApi api;
    late Directory dataDir;

    setUpAll(() async {
      dataDir = Directory.systemTemp.createTempSync('winssh_engine_test_');
      api = await EngineNativeApi.create(
        dataDir: dataDir.path,
        externalLibrary: ExternalLibrary.open(dylib.absolute.path),
      );
    });

    tearDownAll(() async {
      api.dispose();
      dataDir.deleteSync(recursive: true);
    });

    test('hosts CRUD + passthrough roundtrip through frb', () async {
      final created = await api.hosts.create(
        const HostRow(
          id: '',
          user: 'u',
          hostname: 'h.example',
          name: 'boundary',
          passthrough: {'forwards': '[]'},
        ),
      );
      expect(created.id, startsWith('boundary-'));
      expect(created.groupId, 1);

      final rows = await api.hosts.list();
      final row = rows.firstWhere((r) => r.id == created.id);
      expect(row.passthrough['forwards'], '[]');
      expect(row.promptEveryTime, isFalse, reason: '读出由控制器叠加，引擎恒 false');

      await api.hosts.update(row.copyWith(name: 'renamed'));
      final updated = (await api.hosts.list())
          .firstWhere((r) => r.id == created.id);
      expect(updated.name, 'renamed');
      expect(updated.passthrough['forwards'], '[]');

      final groups = await api.hosts.groups();
      expect(groups.any((g) => g.id == 1 && g.name == 'Default'), isTrue);

      await api.hosts.remove(created.id);
      expect(
        (await api.hosts.list()).where((r) => r.id == created.id),
        isEmpty,
      );
    });

    test('credentials import / getPem / rename / remove', () async {
      // 测试专用 fixture 密钥（ssh-keygen 现场生成，非任何真实凭据）。
      const pem = '-----BEGIN OPENSSH PRIVATE KEY-----\n'
          'b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAAAMwAAAAtzc2gtZW\n'
          'QyNTUxOQAAACBzBnlVe27/TP8CiADjL/wpuEepA/htb6H2pljA5piiPwAAAKAettI2HrbS\n'
          'NgAAAAtzc2gtZWQyNTUxOQAAACBzBnlVe27/TP8CiADjL/wpuEepA/htb6H2pljA5piiPw\n'
          'AAAECyN0bu1PYNueQewHtVU/XdkSKn9i5EQLybBV4e/Cd1nnMGeVV7bv9M/wKIAOMv/Cm4\n'
          'R6kD+G1vofamWMDmmKI/AAAAGWVuZ2luZS1ib3VuZGFyeS10ZXN0LW9ubHkBAgME\n'
          '-----END OPENSSH PRIVATE KEY-----\n';
      final imported = await api.credentials.importKey('fixture', pem);
      expect(imported.algorithm, 'ed25519');
      expect(imported.fingerprint, startsWith('SHA256:'));
      expect(imported.encrypted, isFalse);
      expect(await api.credentials.getPem(imported.id), pem);

      await api.credentials.rename(imported.id, 'renamed');
      final list = await api.credentials.list();
      expect(list.single.name, 'renamed');
      expect(list.single.kind, 'private_key');

      await api.credentials.remove(imported.id);
      expect(await api.credentials.list(), isEmpty);
    });

    test('settings roundtrip', () async {
      expect(await api.settings.get('boundary.key'), isNull);
      await api.settings.set('boundary.key', 'v1');
      expect(await api.settings.get('boundary.key'), 'v1');
      await api.settings.set('boundary.key', 'v2');
      expect(await api.settings.get('boundary.key'), 'v2');
    });

    test('ssh event demux: refused connect emits connecting → failed',
        () async {
      final session = await api.ssh.connect(
        const ConnectOptions(
          host: '127.0.0.1',
          port: 1,
          username: 't',
          connectTimeoutMs: 3000,
        ),
      );
      final states = <SessionState>[];
      final done = Completer<void>();
      session.onState.listen((change) {
        states.add(change.state);
        if (change.state == SessionState.failed ||
            change.state == SessionState.disconnected) {
          done.complete();
        }
      });
      await done.future.timeout(const Duration(seconds: 10));
      expect(states.first, SessionState.connecting);
      expect(states.last, SessionState.failed);
      expect(await session.probe(), isFalse);
      expect(await session.backlog(), isEmpty);
      session.dispose();
    });

    test('sftp open on unknown session throws NativeException', () async {
      expect(
        () => api.sftp.open('no-such-session'),
        throwsA(isA<NativeException>()),
      );
    });

    test('transfers list starts empty, clearFinished is a no-op', () async {
      expect(await api.transfers.list(), isEmpty);
      api.transfers.clearFinished();
      expect(await api.transfers.list(), isEmpty);
    });

    test('backup export / inspect / restore (raw + encrypted)', () async {
      final created = await api.hosts.create(
        const HostRow(id: '', user: 'u', hostname: 'backup.example'),
      );

      final export = await api.backup.export();
      expect(export.path, endsWith('.wspbak'));
      expect(export.size, greaterThan(0));
      expect(File(export.path).existsSync(), isTrue);

      final summary = await api.backup.inspect(export.path);
      expect(summary.hosts, greaterThanOrEqualTo(1));
      expect(summary.encrypted, isFalse);

      // 加密导出：错口令报错，正口令可读。
      final enc = await api.backup.export(password: 'pw');
      expect(
        () => api.backup.inspect(enc.path, password: 'wrong'),
        throwsA(isA<NativeException>()),
      );
      final encSummary = await api.backup.inspect(enc.path, password: 'pw');
      expect(encSummary.encrypted, isTrue);

      // 删行 → 整库恢复回来。
      await api.hosts.remove(created.id);
      await api.backup.restore(export.path);
      final rows = await api.hosts.list();
      expect(rows.any((r) => r.id == created.id), isTrue);
    });
  }, skip: missing
      ? 'rust/target/debug/libwinssh_engine.dylib 未构建（cd rust && cargo build）'
      : false);
}