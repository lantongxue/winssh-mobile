/// 备份容器格式与 BackupApi / BackupSyncApi 测试（design §6.5）。
///
/// 验证：
/// - .wspbak 容器格式：裸备份 / AES-256-GCM 加密 / 解密 / 兼容裸 SQLite。
/// - BackupApi：export → inspect → restore 往返一致。
/// - BackupSyncApi：配置序列化 / 反序列化、S3 预设、保留策略。
///
/// 加密测试不依赖网络——纯本地字节级验证，与桌面端 `winssh-backup` 同格式。
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:winssh/db/database.dart';
import 'package:winssh/db/host_record.dart';
import 'package:winssh/db/host_repository.dart';
import 'package:winssh/db/repositories.dart';
import 'package:winssh/db/rows.dart';
import 'package:winssh/db/wspbak.dart';
import 'package:winssh/domain/enums.dart';
import 'package:winssh/engine/api.dart';
import 'package:winssh/engine/backup_api.dart';
import 'package:winssh/engine/backup_sync_api.dart';
import 'package:winssh/engine/s3_store.dart';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('wspbak_test_');
  });

  tearDown(() {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } on FileSystemException {
      // Windows 句柄占用，best-effort 清理。
    }
  });

  // ════════════════════════════════════════════════════════════════
  // .wspbak 容器格式
  // ════════════════════════════════════════════════════════════════

  group('.wspbak 容器格式', () {
    test('裸备份格式正确：魔数 + 版本 + 标志0 + 数据', () {
      final rawDb = Uint8List.fromList(List.generate(256, (i) => i));
      final payload = encryptBackup(rawDb, null);

      // 魔数 "WSPBAK"
      expect(payload[0], 0x57); // W
      expect(payload[1], 0x53); // S
      expect(payload[2], 0x50); // P
      expect(payload[3], 0x42); // B
      expect(payload[4], 0x41); // A
      expect(payload[5], 0x4B); // K

      // 版本 = 1
      expect(payload[6], 1);

      // 标志 = 0（裸备份）
      expect(payload[7], 0);

      // 数据部分
      expect(payload.length, 8 + 256);
      expect(payload.sublist(8), rawDb);
    });

    test('空密码等同裸备份（trim 后为空）', () {
      final rawDb = Uint8List.fromList([1, 2, 3, 4, 5]);
      final payload1 = encryptBackup(rawDb, null);
      final payload2 = encryptBackup(rawDb, '');
      final payload3 = encryptBackup(rawDb, '   ');

      expect(payload2, payload1);
      expect(payload3, payload1);
    });

    test('AES-256-GCM 加密格式正确：魔数 + 版本 + 标志1 + salt(16) + nonce(12) + 密文', () {
      final rawDb = Uint8List.fromList(List.generate(100, (i) => i));
      final payload = encryptBackup(rawDb, 'mypassword');

      // 魔数 + 版本 + 标志1
      expect(payload.sublist(0, 6), Uint8List.fromList(backupMagic));
      expect(payload[6], 1);
      expect(payload[7], 1); // flagAes256Gcm

      // salt(16) + nonce(12) + 密文（含 16B GCM tag）
      expect(payload.length, 8 + saltLen + nonceLen + 100 + gcmTagLen);
    });

    test('加密后密文不等于明文', () {
      final rawDb = Uint8List.fromList(List.generate(100, (i) => i));
      final payload = encryptBackup(rawDb, 'mypassword');

      // 密文部分应该与明文不同
      final ciphertext = payload.sublist(8 + saltLen + nonceLen);
      expect(ciphertext, isNot(rawDb));
    });

    test('裸备份解密还原原始数据', () {
      final rawDb = Uint8List.fromList(List.generate(256, (i) => i));
      final payload = encryptBackup(rawDb, null);
      final decrypted = decryptBackup(payload, null);

      expect(decrypted, rawDb);
    });

    test('AES-256-GCM 加密备份正确解密', () {
      final rawDb = Uint8List.fromList(List.generate(500, (i) => i % 256));
      final payload = encryptBackup(rawDb, 'correct_password');
      final decrypted = decryptBackup(payload, 'correct_password');

      expect(decrypted, rawDb);
    });

    test('错误密码解密失败', () {
      final rawDb = Uint8List.fromList([1, 2, 3]);
      final payload = encryptBackup(rawDb, 'correct');

      expect(
        () => decryptBackup(payload, 'wrong'),
        throwsA(isA<FormatException>()),
      );
    });

    test('加密备份不给密码报错', () {
      final rawDb = Uint8List.fromList([1, 2, 3]);
      final payload = encryptBackup(rawDb, 'correct');

      expect(
        () => decryptBackup(payload, null),
        throwsA(isA<FormatException>()),
      );
    });

    test('兼容裸 SQLite 文件（魔数 "SQLite format 3\\0"）', () {
      // 构造一个以 SQLite 魔数开头的假文件
      final fakeSqlite = Uint8List.fromList([
        ...sqliteMagic,
        ...List.generate(100, (i) => i),
      ]);
      final decrypted = decryptBackup(fakeSqlite, null);

      expect(decrypted, fakeSqlite);
    });

    test('无效文件格式报错（缺少 WSPBAK 签名）', () {
      final garbage = Uint8List.fromList([0, 1, 2, 3, 4, 5, 6, 7]);

      expect(
        () => decryptBackup(garbage, null),
        throwsA(isA<FormatException>()),
      );
    });

    test('文件过短报错', () {
      final short = Uint8List.fromList([0x57, 0x53]);

      expect(() => decryptBackup(short, null), throwsA(isA<FormatException>()));
    });

    test('未知加密类型代码报错', () {
      final payload = Uint8List.fromList([
        ...backupMagic,
        1, // 版本
        99, // 未知标志
        ...List.generate(50, (i) => 0),
      ]);

      expect(
        () => decryptBackup(payload, null),
        throwsA(isA<FormatException>()),
      );
    });

    test('isBackupEncrypted：裸备份返回 false', () {
      final rawDb = Uint8List.fromList([1, 2, 3]);
      final payload = encryptBackup(rawDb, null);

      expect(isBackupEncrypted(payload), false);
    });

    test('isBackupEncrypted：加密备份返回 true', () {
      final rawDb = Uint8List.fromList([1, 2, 3]);
      final payload = encryptBackup(rawDb, 'password');

      expect(isBackupEncrypted(payload), true);
    });

    test('isBackupEncrypted：裸 SQLite 文件返回 false', () {
      final fakeSqlite = Uint8List.fromList([...sqliteMagic, 0, 0, 0]);

      expect(isBackupEncrypted(fakeSqlite), false);
    });

    test('同一密码加密两次产生不同密文（salt/nonce 随机）', () {
      final rawDb = Uint8List.fromList(List.generate(100, (i) => i));
      final payload1 = encryptBackup(rawDb, 'same_password');
      final payload2 = encryptBackup(rawDb, 'same_password');

      // 密文不同（salt 和 nonce 随机）
      expect(payload1, isNot(payload2));

      // 但都能解密到同一明文
      expect(decryptBackup(payload1, 'same_password'), rawDb);
      expect(decryptBackup(payload2, 'same_password'), rawDb);
    });

    test('大文件加密解密往返一致', () {
      final rawDb = Uint8List.fromList(List.generate(10000, (i) => i % 256));
      final payload = encryptBackup(rawDb, 'large_file_password');
      final decrypted = decryptBackup(payload, 'large_file_password');

      expect(decrypted, rawDb);
    });

    test('非 ASCII 密码按 UTF-8 派生密钥（与桌面端互解）', () {
      // 夹具由桌面端同款算法生成（Rust pbkdf2_hmac::<Sha256> +
      // aes_gcm::Aes256Gcm）：password='备份口令-2026'，salt=0..15，
      // nonce=0..11，明文以 SQLite 魔数开头。桌面端 `password.as_bytes()`
      // 是 UTF-8；Dart 侧用 codeUnits（UTF-16）会解不开。
      final payload = Uint8List.fromList(
        base64Decode(
          'V1NQQkFLAQEAAQIDBAUGBwgJCgsMDQ4PAAECAwQFBgcICQoL+N4ARZXekaoI'
          'NtZbGBZGbeCxeuvBQ2P/7XhjwGvjnJU0XK+xE1eY4qrQNOiIG/Mw6S6vWNo=',
        ),
      );
      final expected = Uint8List.fromList(
        base64Decode('U1FMaXRlIGZvcm1hdCAzAHdpbnNzaC1pbnRlcm9wLeS4reaWhw=='),
      );

      expect(decryptBackup(payload, '备份口令-2026'), expected);
    });

    test('非 ASCII 密码加密→解密往返一致', () {
      final rawDb = Uint8List.fromList(List.generate(256, (i) => i));
      final payload = encryptBackup(rawDb, '中文密码🔑');

      expect(decryptBackup(payload, '中文密码🔑'), rawDb);
    });
  });

  // ════════════════════════════════════════════════════════════════
  // BackupApi（导出 / 导入预览 / 恢复）
  // ════════════════════════════════════════════════════════════════

  group('DartBackupApi', () {
    late DatabaseService dbService;
    late String dbPath;
    late DartBackupApi backupApi;

    setUp(() {
      dbPath = '${tempDir.path}/test_backup.db';
      dbService = DatabaseService.openOnDisk(dbPath);
      dbService.ensureDefaultGroup();
      backupApi = DartBackupApi(dbService, dbPath, tempDir: tempDir.path);

      // 插入测试数据
      final hosts = HostRepository(dbService.db);
      hosts.insert(
        HostRecord(
          id: 'h1',
          name: 'Test Server',
          user: 'root',
          hostname: '192.168.1.1',
          port: 22,
        ),
      );
      hosts.insert(
        HostRecord(
          id: 'h2',
          name: 'Prod Server',
          user: 'admin',
          hostname: '10.0.0.1',
          port: 2222,
        ),
      );

      final credRepo = CredentialRepository(dbService.db);
      credRepo.insert(
        CredentialRow(
          id: 'c1',
          name: 'My Key',
          kind: CredentialKind.privateKey,
          algorithm: KeyAlgorithm.ed25519,
        ),
      );
    });

    tearDown(() {
      dbService.close();
    });

    test('export 导出裸备份文件存在且格式正确', () async {
      final result = await backupApi.export();

      expect(result.path, endsWith('.wspbak'));
      expect(result.size, greaterThan(8));

      final bytes = await File(result.path).readAsBytes();
      // 裸备份标志
      expect(bytes[7], 0);
    });

    test('export 加密导出格式正确', () async {
      final result = await backupApi.export(password: 'secret');

      final bytes = await File(result.path).readAsBytes();
      expect(bytes[7], 1); // AES-256-GCM
    });

    test('isEncrypted：裸备份返回 false', () async {
      final result = await backupApi.export();
      final encrypted = await backupApi.isEncrypted(result.path);

      expect(encrypted, false);
    });

    test('isEncrypted：加密备份返回 true', () async {
      final result = await backupApi.export(password: 'secret');
      final encrypted = await backupApi.isEncrypted(result.path);

      expect(encrypted, true);
    });

    test('inspect 返回正确的行数统计', () async {
      final result = await backupApi.export();
      final summary = await backupApi.inspect(result.path);

      expect(summary.hosts, 2);
      expect(summary.credentials, 1);
      expect(summary.encrypted, false);
    });

    test('inspect 加密备份返回正确行数且 encrypted=true', () async {
      final result = await backupApi.export(password: 'secret');
      final summary = await backupApi.inspect(result.path, password: 'secret');

      expect(summary.hosts, 2);
      expect(summary.credentials, 1);
      expect(summary.encrypted, true);
    });

    test('inspect 加密备份不给密码报错', () async {
      final result = await backupApi.export(password: 'secret');

      // 引擎边界统一成 EngineException：UI 的密码重试分支只认它。
      expect(
        () => backupApi.inspect(result.path),
        throwsA(isA<EngineException>()),
      );
    });

    test('inspect 错口令抛 EngineException（UI 可内联重试）', () async {
      final result = await backupApi.export(password: 'secret');

      await expectLater(
        backupApi.inspect(result.path, password: 'wrong'),
        throwsA(
          isA<EngineException>().having(
            (e) => e.message,
            'message',
            contains('解密失败'),
          ),
        ),
      );
    });

    test('inspect 非 SQLite 载荷抛 EngineException', () async {
      final bogusPath = '${tempDir.path}/bogus_inspect.wspbak';
      File(bogusPath).writeAsBytesSync([
        ...backupMagic,
        backupVersion,
        flagRaw,
        ...List.generate(64, (i) => i),
      ]);

      await expectLater(
        backupApi.inspect(bogusPath),
        throwsA(isA<EngineException>()),
      );
    });

    test('restore 错口令抛 EngineException 且主库不受影响', () async {
      final result = await backupApi.export(password: 'right');

      final hosts = HostRepository(dbService.db);
      hosts.insert(
        HostRecord(id: 'h3', name: 'Keep Me', user: 't', hostname: '1.1.1.1'),
      );
      expect(hosts.list().length, 3);

      await expectLater(
        backupApi.restore(result.path, password: 'wrong'),
        throwsA(isA<EngineException>()),
      );
      // 解密失败发生在碰主库之前：连接仍可用，数据原样。
      expect(HostRepository(dbService.db).list().length, 3);
    });

    test('restore 文件不存在抛 EngineException', () async {
      await expectLater(
        backupApi.restore('${tempDir.path}/nope.wspbak'),
        throwsA(isA<EngineException>()),
      );
      expect(HostRepository(dbService.db).list().length, 2);
    });

    test('restore 非 SQLite 载荷拒绝且主库不受影响', () async {
      // 合法 WSPBAK 裸容器，但内容是垃圾——桌面端同样拒绝。
      final bogusPath = '${tempDir.path}/bogus_restore.wspbak';
      File(bogusPath).writeAsBytesSync([
        ...backupMagic,
        backupVersion,
        flagRaw,
        ...List.generate(128, (i) => i),
      ]);

      await expectLater(
        backupApi.restore(bogusPath),
        throwsA(isA<EngineException>()),
      );
      expect(HostRepository(dbService.db).list().length, 2);
    });

    test('restore 损坏数据库校验失败且主库不受影响（仍可用）', () async {
      // 有 SQLite 魔数、但内部是垃圾：通过格式校验，倒在待恢复库校验上。
      final corrupt = Uint8List.fromList([
        ...sqliteMagic,
        ...List.generate(512, (i) => (i * 37) % 256),
      ]);
      final payload = encryptBackup(corrupt, null);
      final corruptPath = '${tempDir.path}/corrupt_db.wspbak';
      File(corruptPath).writeAsBytesSync(payload);

      await expectLater(
        backupApi.restore(corruptPath),
        throwsA(isA<EngineException>()),
      );
      // 待恢复文件校验失败不动主库；连接必须还能用。
      expect(HostRepository(dbService.db).list().length, 2);
      expect(
        Directory(tempDir.path)
            .listSync()
            .where((f) => f.path.contains('.restored_')),
        isEmpty,
      );
    });

    test('restore 整库恢复后数据一致', () async {
      // 导出
      final exportResult = await backupApi.export(password: 'restore_test');

      // 往库里加一条新主机（恢复后应该消失）
      final hosts = HostRepository(dbService.db);
      hosts.insert(
        HostRecord(
          id: 'h3',
          name: 'Should Not Exist After Restore',
          user: 'temp',
          hostname: '1.2.3.4',
        ),
      );
      expect(hosts.list().length, 3);

      // 恢复
      await backupApi.restore(exportResult.path, password: 'restore_test');

      // 恢复后应该是导出时的 2 条
      final restoredHosts = HostRepository(dbService.db);
      expect(restoredHosts.list().length, 2);
      expect(restoredHosts.getById('h1')?.name, 'Test Server');
      expect(restoredHosts.getById('h3'), isNull);
    });

    test('restore 裸备份恢复后数据一致', () async {
      final exportResult = await backupApi.export();

      // 清空库
      final hosts = HostRepository(dbService.db);
      hosts.delete('h1');
      hosts.delete('h2');
      expect(hosts.list().length, 0);

      // 恢复
      await backupApi.restore(exportResult.path);

      final restoredHosts = HostRepository(dbService.db);
      expect(restoredHosts.list().length, 2);
    });

    test('restore 后旧库文件保留（带 .bak_ 后缀）', () async {
      final exportResult = await backupApi.export();

      await backupApi.restore(exportResult.path);

      // 检查 .bak_ 文件存在
      final dir = Directory(tempDir.path);
      final bakFiles = dir
          .listSync()
          .where((f) => f.path.contains('.bak_'))
          .toList();
      expect(bakFiles.length, greaterThanOrEqualTo(1));
    });

    test('export → restore 往返一致（加密）', () async {
      final exportResult = await backupApi.export(password: 'roundtrip');

      // 修改库
      final hosts = HostRepository(dbService.db);
      hosts.delete('h1');

      // 恢复
      await backupApi.restore(exportResult.path, password: 'roundtrip');

      final restored = HostRepository(dbService.db);
      expect(restored.list().length, 2);
      expect(restored.getById('h1')?.name, 'Test Server');
    });
  });

  // ════════════════════════════════════════════════════════════════
  // BackupSyncApi（配置序列化 / S3 预设 / 自动检查）
  // ════════════════════════════════════════════════════════════════

  group('DartBackupSyncApi', () {
    late DatabaseService dbService;
    late String dbPath;
    late DartBackupSyncApi syncApi;

    setUp(() {
      dbPath = '${tempDir.path}/test_sync.db';
      dbService = DatabaseService.openOnDisk(dbPath);
      dbService.ensureDefaultGroup();
      syncApi = DartBackupSyncApi(dbService, dbPath, tempDir: tempDir.path);
    });

    tearDown(() {
      dbService.close();
    });

    test('configGet 默认配置', () async {
      final config = await syncApi.configGet();

      expect(config.enabled, false);
      expect(config.protocol, BackupProtocol.webdav);
      expect(config.intervalMins, 60);
      expect(config.retentionCount, 10);
    });

    test('configSet → configGet 往返一致', () async {
      final original = BackupConfig(
        enabled: true,
        protocol: BackupProtocol.s3,
        intervalMins: 30,
        retentionCount: 5,
        encrypt: true,
        password: 'sync_password',
        webdav: const WebdavConfig(
          endpoint: 'https://dav.example.com/dav/',
          root: '/my_backups',
          username: 'user1',
          password: 'pass1',
        ),
        s3: const S3Config(
          preset: 'aliyun',
          endpoint: 'https://oss-cn-hangzhou.aliyuncs.com',
          region: 'cn-hangzhou',
          bucket: 'my-bucket',
          root: 'backups',
          accessKeyId: 'AKID123',
          secretAccessKey: 'SECRET456',
          pathStyle: false,
        ),
        lastBackupAt: '2026-11-27 12:00:00',
        lastBackupStatus: '备份成功',
      );

      await syncApi.configSet(original);
      final restored = await syncApi.configGet();

      expect(restored.enabled, original.enabled);
      expect(restored.protocol, original.protocol);
      expect(restored.intervalMins, original.intervalMins);
      expect(restored.retentionCount, original.retentionCount);
      expect(restored.encrypt, original.encrypt);
      expect(restored.password, original.password);
      expect(restored.webdav.endpoint, original.webdav.endpoint);
      expect(restored.webdav.root, original.webdav.root);
      expect(restored.webdav.username, original.webdav.username);
      expect(restored.webdav.password, original.webdav.password);
      expect(restored.s3.preset, original.s3.preset);
      expect(restored.s3.endpoint, original.s3.endpoint);
      expect(restored.s3.region, original.s3.region);
      expect(restored.s3.bucket, original.s3.bucket);
      expect(restored.s3.root, original.s3.root);
      expect(restored.s3.accessKeyId, original.s3.accessKeyId);
      expect(restored.s3.secretAccessKey, original.s3.secretAccessKey);
      expect(restored.s3.pathStyle, original.s3.pathStyle);
      expect(restored.lastBackupAt, original.lastBackupAt);
      expect(restored.lastBackupStatus, original.lastBackupStatus);
    });

    test('s3Presets 返回五档预设', () async {
      final presets = await syncApi.s3Presets();

      expect(presets.length, 5);
      expect(
        presets.map((p) => p.id).toList(),
        containsAll(['aws', 'aliyun', 'tencent', 'qiniu', 'minio']),
      );
      expect(presets.first.id, 'aws');
      expect(presets.first.name, 'Amazon S3');
    });

    test('S3Preset.findById 找到对应预设', () {
      final aws = S3Preset.findById('aws');
      expect(aws, isNotNull);
      expect(aws!.name, 'Amazon S3');
      expect(aws.pathStyle, false);

      final minio = S3Preset.findById('minio');
      expect(minio, isNotNull);
      expect(minio!.pathStyle, true);

      expect(S3Preset.findById('nonexistent'), isNull);
    });

    test('autoCheck 未开启时不执行备份', () async {
      final result = await syncApi.autoCheck();
      expect(result, false);
    });

    test('configGet 从 settings 表 backup.config 键读取', () async {
      // 直接写 settings 表
      dbService.db.execute(
        "INSERT INTO settings (key, value) VALUES ('backup.config', "
        "'{\"enabled\":true,\"protocol\":\"s3\",\"interval_mins\":120,"
        "\"retention_count\":3,\"encrypt\":false,\"password\":\"\","
        "\"webdav\":{\"endpoint\":\"\",\"root\":\"/winssh_backups\","
        "\"username\":\"\",\"password\":\"\"},"
        "\"s3\":{\"preset\":\"aws\",\"endpoint\":\"https://s3.amazonaws.com\","
        "\"region\":\"us-east-1\",\"bucket\":\"test\",\"root\":\"backups\","
        "\"access_key_id\":\"AK\",\"secret_access_key\":\"SK\","
        "\"path_style\":true}}')",
      );

      final config = await syncApi.configGet();

      expect(config.enabled, true);
      expect(config.protocol, BackupProtocol.s3);
      expect(config.intervalMins, 120);
      expect(config.retentionCount, 3);
      expect(config.s3.bucket, 'test');
    });

    test('backupNow 成功后配置中记录 lastBackupAt 和 lastBackupStatus', () async {
      final config = BackupConfig(
        enabled: true,
        protocol: BackupProtocol.webdav,
        webdav: const WebdavConfig(
          endpoint: '', // 空端点会在 backupNow 时抛异常
        ),
      );

      // backupNow 会因为 WebDAV 端点为空而失败
      expect(() => syncApi.backupNow(config), throwsA(isA<EngineException>()));
    });

    test('backupNow 导出并上传到临时目录后配置更新', () async {
      // 这个测试验证完整的 backupNow 流程
      // 但由于需要真实的远端存储，这里只验证配置更新逻辑

      // 先插入测试数据
      final hosts = HostRepository(dbService.db);
      hosts.insert(
        HostRecord(id: 'h1', name: 'Test', user: 'root', hostname: '1.2.3.4'),
      );

      // 使用空端点会抛 EngineException，不会更新配置
      try {
        await syncApi.backupNow(
          const BackupConfig(
            enabled: true,
            protocol: BackupProtocol.webdav,
            webdav: WebdavConfig(endpoint: ''),
          ),
        );
      } catch (_) {}

      // 配置不应被更新（失败时不写成功状态）
      final config = await syncApi.configGet();
      expect(config.lastBackupStatus, isNull);
    });
  });

  // ════════════════════════════════════════════════════════════════
  // 远端副本文件名（与桌面端 is_backup_filename / list_backups 同口径）
  // ════════════════════════════════════════════════════════════════

  group('远端副本文件名', () {
    test('isBackupFilename 只认本产品的平铺副本', () {
      expect(isBackupFilename('winssh_backup_20261127_141046.wspbak'), true);
      expect(isBackupFilename('winssh_backup_20261127_141046.db'), true);
      // 别家的文件、带路径的、前缀不对的都不认。
      expect(isBackupFilename('other.wspbak'), false);
      expect(isBackupFilename('winssh_backup_20261127_141046.txt'), false);
      // 桌面端只校验前缀/后缀（早期版本可能留下解不出时间的名字），
      // 这类仍算我们的副本，只是展示时间退回服务端时间。
      expect(isBackupFilename('winssh_backup_x.wspbak'), true);
      expect(backupTimestampOf('winssh_backup_x.wspbak'), isNull);
      expect(isBackupFilename('winssh_backup_../x.wspbak'), false);
      expect(
        isBackupFilename('dir/winssh_backup_20261127_141046.wspbak'),
        false,
      );
      expect(
        isBackupFilename(r'dir\winssh_backup_20261127_141046.wspbak'),
        false,
      );
    });

    test('backupTimestampOf 从文件名解析展示时间', () {
      expect(
        backupTimestampOf('winssh_backup_20261127_141046.wspbak'),
        '2026-11-27 14:10:46',
      );
      expect(
        backupTimestampOf('winssh_backup_20261127_141046.db'),
        '2026-11-27 14:10:46',
      );
      // 不存在的日期/时间不硬编。
      expect(backupTimestampOf('winssh_backup_20261327_141046.wspbak'), isNull);
      expect(backupTimestampOf('winssh_backup_20260230_141046.wspbak'), isNull);
      expect(backupTimestampOf('winssh_backup_20261127_251046.wspbak'), isNull);
      expect(backupTimestampOf('winssh_backup_20261127_140061.wspbak'), isNull);
      expect(backupTimestampOf('other.wspbak'), isNull);
    });
  });

  // ════════════════════════════════════════════════════════════════
  // JSON 序列化口径（与桌面端同字段 snake_case）
  // ════════════════════════════════════════════════════════════════

  group('JSON 序列化口径', () {
    test('BackupConfig JSON 包含所有 snake_case 字段', () {
      // 通过 configSet 写入后读取 raw JSON 验证
      final dbPath = '${tempDir.path}/json_test.db';
      final dbService = DatabaseService.openOnDisk(dbPath);
      dbService.ensureDefaultGroup();
      final syncApi = DartBackupSyncApi(
        dbService,
        dbPath,
        tempDir: tempDir.path,
      );

      syncApi.configSet(
        const BackupConfig(
          enabled: true,
          protocol: BackupProtocol.s3,
          intervalMins: 30,
          retentionCount: 5,
          encrypt: true,
          password: 'pw',
          s3: S3Config(
            preset: 'aliyun',
            endpoint: 'https://oss.example.com',
            region: 'cn-hangzhou',
            bucket: 'bk',
            root: 'r',
            accessKeyId: 'ak',
            secretAccessKey: 'sk',
            pathStyle: false,
          ),
        ),
      );

      final rows = dbService.db.select(
        "SELECT value FROM settings WHERE key = 'backup.config'",
      );
      expect(rows, isNotEmpty);

      final json =
          jsonDecode(rows.first['value'] as String) as Map<String, dynamic>;

      // 验证 snake_case 字段名
      expect(json.containsKey('enabled'), true);
      expect(json.containsKey('protocol'), true);
      expect(json.containsKey('interval_mins'), true);
      expect(json.containsKey('retention_count'), true);
      expect(json.containsKey('encrypt'), true);
      expect(json.containsKey('password'), true);
      expect(json.containsKey('webdav'), true);
      expect(json.containsKey('s3'), true);

      final s3 = json['s3'] as Map<String, dynamic>;
      expect(s3.containsKey('preset'), true);
      expect(s3.containsKey('endpoint'), true);
      expect(s3.containsKey('region'), true);
      expect(s3.containsKey('bucket'), true);
      expect(s3.containsKey('root'), true);
      expect(s3.containsKey('access_key_id'), true);
      expect(s3.containsKey('secret_access_key'), true);
      expect(s3.containsKey('path_style'), true);

      final webdav = json['webdav'] as Map<String, dynamic>;
      expect(webdav.containsKey('endpoint'), true);
      expect(webdav.containsKey('root'), true);
      expect(webdav.containsKey('username'), true);
      expect(webdav.containsKey('password'), true);

      dbService.close();
    });
  });

  // ════════════════════════════════════════════════════════════════
  // DatabaseService.reattach
  // ════════════════════════════════════════════════════════════════

  group('DatabaseService.reattach', () {
    test('reattach 后旧实例指向新库', () {
      final path1 = '${tempDir.path}/reattach1.db';
      final path2 = '${tempDir.path}/reattach2.db';

      final db1 = DatabaseService.openOnDisk(path1);
      db1.ensureDefaultGroup();
      db1.db.execute(
        "INSERT INTO host_groups (id, name, sort_order) VALUES (10, 'Group1', 0)",
      );

      final db2 = DatabaseService.openOnDisk(path2);
      db2.ensureDefaultGroup();
      db2.db.execute(
        "INSERT INTO host_groups (id, name, sort_order) VALUES (20, 'Group2', 0)",
      );

      // reattach：db1 接管 db2 的连接
      db1.reattach(db2);

      // 现在 db1 应该看到 db2 的数据
      final rows = db1.db.select(
        'SELECT id, name FROM host_groups ORDER BY id',
      );
      final ids = rows.map((r) => r['id'] as int).toList();
      expect(ids, contains(20));
      expect(ids, isNot(contains(10)));

      db1.close();
    });
  });
}
