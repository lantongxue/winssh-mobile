/// 启动密码加盐哈希与恒定时间校验（纯 Dart pointycastle PBKDF2-HMAC-SHA256）。
///
/// 不落盘任何明文密码/PIN/图案；存储格式：
/// `v1:pbkdf2_sha256:<rounds>:<salt_base64>:<hash_base64>`
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import 'app_lock_models.dart';

class AppLockCrypto {
  const AppLockCrypto({this.rounds = defaultRounds});

  /// 默认 60,000 轮 PBKDF2-HMAC-SHA256：兼顾抗暴力破解强度与移动端验证响应速度。
  static const int defaultRounds = 60000;
  static const int _saltLength = 16;
  static const int _derivedKeyLength = 32;
  static const String _version = 'v1';
  static const String _algorithm = 'pbkdf2_sha256';

  final int rounds;

  /// 为给定密码类型与明文生成随机盐哈希串。
  String hashSecret(AppLockType type, String secret, {Uint8List? salt}) {
    final usedSalt = salt ?? _randomSalt();
    final derived = _derive(type, secret, usedSalt, rounds);
    return '$_version:$_algorithm:$rounds:'
        '${base64Encode(usedSalt)}:${base64Encode(derived)}';
  }

  /// 校验输入密码是否与已存哈希匹配（恒定时间字节比较）。
  bool verifySecret(AppLockType type, String secret, String encodedHash) {
    final parts = encodedHash.split(':');
    if (parts.length != 5) return false;
    if (parts[0] != _version || parts[1] != _algorithm) return false;

    final parsedRounds = int.tryParse(parts[2]);
    if (parsedRounds == null || parsedRounds <= 0) return false;

    final Uint8List salt;
    final Uint8List expected;
    try {
      salt = base64Decode(parts[3]);
      expected = base64Decode(parts[4]);
    } on FormatException {
      return false;
    }
    if (salt.isEmpty || expected.isEmpty) return false;

    final actual = _derive(
      type,
      secret,
      salt,
      parsedRounds,
      keyLength: expected.length,
    );
    return _constantTimeEquals(actual, expected);
  }

  Uint8List _randomSalt() {
    final rng = Random.secure();
    return Uint8List.fromList(
      List.generate(_saltLength, (_) => rng.nextInt(256)),
    );
  }

  /// 域隔离输入：拼入锁类型前缀，避免 PIN / 图案 / 自定义密码之间发生跨模式碰撞。
  Uint8List _derive(
    AppLockType type,
    String secret,
    Uint8List salt,
    int iterations, {
    int keyLength = _derivedKeyLength,
  }) {
    final input = Uint8List.fromList(
      utf8.encode('winssh.app_lock.${type.storageValue}:$secret'),
    );
    final derivator = PBKDF2KeyDerivator(HMac.withDigest(SHA256Digest()))
      ..init(Pbkdf2Parameters(salt, iterations, keyLength));
    return derivator.process(input);
  }

  bool _constantTimeEquals(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}
