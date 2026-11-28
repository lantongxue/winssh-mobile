/// `.wspbak` 备份容器格式：与桌面端 `winssh-backup/src/lib.rs` 逐字节一致。
///
/// 容器布局（design §6.5）：
/// ```text
/// 偏移  长度  内容
/// 0     6    魔数 "WSPBAK"
/// 6     1    版本 = 1
/// 7     1    标志：0 = 明文裸备份 / 1 = AES-256-GCM
/// 8     …    明文：SQLite 快照本体
///           加密：salt(16) + nonce(12) + 密文（含 16B GCM tag）
///           密钥派生：PBKDF2-SHA256，100,000 轮，32B 密钥
/// ```
///
/// 解密兼容裸 SQLite 文件（`SQLite format 3\0` 魔数，桌面端同款兼容）。
/// 不复用 Rust 代码、不引加密原生依赖——纯 pointycastle Dart 实现。
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// 备份文件魔数头。
const List<int> backupMagic = [0x57, 0x53, 0x50, 0x42, 0x41, 0x4B]; // "WSPBAK"

/// 备份格式版本。
const int backupVersion = 1;

/// 未加密标志（裸备份）。
const int flagRaw = 0;

/// AES-256-GCM 加密标志。
const int flagAes256Gcm = 1;

/// PBKDF2 迭代次数。
const int pbkdf2Rounds = 100000;

/// 盐长度（16 字节）。
const int saltLen = 16;

/// Nonce 长度（12 字节，96 位）。
const int nonceLen = 12;

/// AES-256-GCM 认证标签长度（16 字节）。
const int gcmTagLen = 16;

/// 裸 SQLite 文件魔数（前 16 字节）。
const List<int> sqliteMagic = [
  0x53,
  0x51,
  0x4C,
  0x69,
  0x74,
  0x65,
  0x20,
  0x66,
  0x6F,
  0x72,
  0x6D,
  0x61,
  0x74,
  0x20,
  0x33,
  0x00,
]; // "SQLite format 3\0"

/// 将数据库二进制快照打包为备份数据包。
///
/// 若 [password] 存在且非空（trim 后），使用 AES-256-GCM 加密；
/// 否则输出带有 Raw 标志的裸备份数据包。
///
/// 与桌面端 `encrypt_backup` 逐字节一致。
Uint8List encryptBackup(Uint8List rawDb, String? password) {
  final pw = (password ?? '').trim();

  if (pw.isEmpty) {
    // 裸备份：魔数(6) + 版本(1) + 标志0(1) + 数据
    final out = Uint8List(8 + rawDb.length);
    out.setRange(0, 6, backupMagic);
    out[6] = backupVersion;
    out[7] = flagRaw;
    out.setRange(8, 8 + rawDb.length, rawDb);
    return out;
  }

  // AES-256-GCM 加密
  final rng = Random.secure();
  final salt = Uint8List.fromList(
    List.generate(saltLen, (_) => rng.nextInt(256)),
  );
  final nonceBytes = Uint8List.fromList(
    List.generate(nonceLen, (_) => rng.nextInt(256)),
  );

  // PBKDF2-HMAC-SHA256 派生 32B 密钥
  final key = _deriveKey(pw, salt);

  // AES-256-GCM 加密（GCM tag 自动附加在密文末尾）
  final cipher = GCMBlockCipher(AESEngine())
    ..init(
      true,
      AEADParameters(
        KeyParameter(key),
        gcmTagLen * 8,
        nonceBytes,
        Uint8List(0),
      ),
    );
  final ciphertext = cipher.process(rawDb);

  // 组装：魔数(6) + 版本(1) + 标志(1) + salt(16) + nonce(12) + 密文(含tag)
  final out = Uint8List(8 + saltLen + nonceLen + ciphertext.length);
  out.setRange(0, 6, backupMagic);
  out[6] = backupVersion;
  out[7] = flagAes256Gcm;
  out.setRange(8, 8 + saltLen, salt);
  out.setRange(8 + saltLen, 8 + saltLen + nonceLen, nonceBytes);
  out.setRange(
    8 + saltLen + nonceLen,
    8 + saltLen + nonceLen + ciphertext.length,
    ciphertext,
  );
  return out;
}

/// 解析并解密备份数据包，还原出原始 SQLite 数据库字节流。
///
/// 兼容直接上传的原始 SQLite 数据库文件（魔数以 `SQLite format 3\0` 开头）。
///
/// 与桌面端 `decrypt_backup` 逐字节一致。
Uint8List decryptBackup(Uint8List payload, String? password) {
  // 兼容未经封装的原生 SQLite 库文件
  if (payload.length >= sqliteMagic.length &&
      _startsWith(payload, sqliteMagic)) {
    return payload;
  }

  if (payload.length < 8 || !_startsWith(payload, backupMagic)) {
    throw const FormatException('无效的备份文件格式：缺少 WSPBAK 签名');
  }

  final version = payload[6];
  if (version != backupVersion) {
    throw FormatException('不受支持的备份版本号：$version');
  }

  final flag = payload[7];
  switch (flag) {
    case flagRaw:
      // 裸备份，直接提取数据
      return Uint8List.sublistView(payload, 8);
    case flagAes256Gcm:
      final pw = (password ?? '').trim();
      if (pw.isEmpty) {
        throw const FormatException('此备份已通过 AES 加密，请输入解密密码');
      }

      final minLen = 8 + saltLen + nonceLen + gcmTagLen;
      if (payload.length < minLen) {
        throw const FormatException('备份文件损坏：数据长度过短');
      }

      final salt = Uint8List.sublistView(payload, 8, 8 + saltLen);
      final nonceBytes = Uint8List.sublistView(
        payload,
        8 + saltLen,
        8 + saltLen + nonceLen,
      );
      final ciphertext = Uint8List.sublistView(payload, 8 + saltLen + nonceLen);

      final key = _deriveKey(pw, salt);

      final cipher = GCMBlockCipher(AESEngine())
        ..init(
          false,
          AEADParameters(
            KeyParameter(key),
            gcmTagLen * 8,
            nonceBytes,
            Uint8List(0),
          ),
        );

      try {
        return cipher.process(ciphertext);
      } on InvalidCipherTextException {
        throw const FormatException('解密失败：密码错误或备份文件已损坏');
      }
    default:
      throw FormatException('未知的加密类型代码：$flag');
  }
}

/// 判断备份数据包是否为加密格式（只读容器头，不解密）。
///
/// 裸 SQLite 文件返回 false（桌面端同款兼容）。
bool isBackupEncrypted(Uint8List payload) {
  // 裸 SQLite 文件不算加密
  if (payload.length >= sqliteMagic.length &&
      _startsWith(payload, sqliteMagic)) {
    return false;
  }
  if (payload.length < 8 || !_startsWith(payload, backupMagic)) {
    return false;
  }
  return payload[7] == flagAes256Gcm;
}

// ── 内部 ──────────────────────────────────────────────────────

/// PBKDF2-HMAC-SHA256 派生 32B 密钥。
///
/// 与桌面端 `pbkdf2_hmac::<Sha256>(password.as_bytes(), salt, 100_000, &mut key)`
/// 一致：密码必须先按 UTF-8 编码。用 `codeUnits`（UTF-16 码元）会把中文等
/// 非 ASCII 密码编错字节，和桌面端互相解不开。
Uint8List _deriveKey(String password, Uint8List salt) {
  final pwBytes = Uint8List.fromList(utf8.encode(password));
  final params = PBKDF2KeyDerivator(HMac.withDigest(SHA256Digest()))
    ..init(Pbkdf2Parameters(salt, pbkdf2Rounds, 32));
  return params.process(pwBytes);
}

/// 检查 [payload] 是否以 [magic] 开头。
bool _startsWith(Uint8List payload, List<int> magic) {
  if (payload.length < magic.length) return false;
  for (var i = 0; i < magic.length; i++) {
    if (payload[i] != magic[i]) return false;
  }
  return true;
}
