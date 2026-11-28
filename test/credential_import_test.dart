/// 私钥导入校验（与桌面端同口径）：
/// - 指纹 = 公钥 wire 字节 SHA256（`ssh-keygen -lf` / 桌面端 `ssh-key`）；
/// - 算法从私钥本身识别，不靠文件名/文本猜测；
/// - 加密私钥必须给对口令，导入即校验，避免存一份解不开的钥匙。
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:winssh/engine/dart_engine.dart';

String _readFixture(String name) =>
    File('test/fixtures/ssh/$name').readAsStringSync();

/// 从 OpenSSH 公钥行（`ssh-ed25519 AAAA... comment`）算 SHA256 指纹。
String _pubFingerprint(String pubLine) {
  final b64 = pubLine.trim().split(RegExp(r'\s+'))[1];
  final digest = sha256.convert(base64.decode(b64));
  return 'SHA256:${base64.encode(digest.bytes).replaceAll('=', '')}';
}

void main() {
  late Directory tempDir;
  late DartEngineApi engine;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('winssh_cred_');
    engine = DartEngineApi.forTest(dbPath: '${tempDir.path}/test.db');
  });

  tearDown(() {
    try {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows 句柄占用，best-effort 清理。
    }
  });

  test('明文 Ed25519 私钥：算法/指纹/未加密', () async {
    final imported = await engine.credentials.importKey(
      'plain',
      _readFixture('id_ed25519'),
    );
    expect(imported.algorithm, 'ed25519');
    expect(imported.encrypted, isFalse);
    expect(imported.fingerprint, _pubFingerprint(_readFixture('id_ed25519.pub')));
  });

  test('加密私钥：缺口令/口令错误拒绝，正确口令可导入', () async {
    final pem = _readFixture('id_ed25519_enc');

    await expectLater(
      engine.credentials.importKey('enc', pem),
      throwsFormatException,
    );
    await expectLater(
      engine.credentials.importKey('enc', pem, passphrase: 'wrong'),
      throwsFormatException,
    );

    final imported = await engine.credentials.importKey(
      'enc',
      pem,
      passphrase: 'test-passphrase',
    );
    expect(imported.encrypted, isTrue);
    expect(imported.fingerprint, _pubFingerprint(_readFixture('id_ed25519_enc.pub')));
    expect(await engine.credentials.getPem(imported.id), pem);
  });

  test('非私钥文本拒绝导入', () async {
    await expectLater(
      engine.credentials.importKey('bad', 'not a key at all'),
      throwsFormatException,
    );
    await expectLater(
      engine.credentials.importKey(
        'bad',
        '-----BEGIN PRIVATE KEY-----\nAAAA\n-----END PRIVATE KEY-----',
      ),
      throwsFormatException,
    );
  });
}
