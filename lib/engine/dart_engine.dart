/// Dart 引擎聚合实现：全真实实现（design §3.5 / §6.5）。
///
/// - hosts / credentials / trusted_hosts / settings：磁盘 SQLite（与桌面端
///   同一 schema，§6.2）；
/// - SSH / SFTP / Transfers：dartssh2，FTP/FTPS：ftpconnect（§3.3–3.5）；
/// - 备份：真实的 `.wspbak` 导出/导入/恢复；WebDAV/S3 同步。
library;

// ignore_for_file: prefer_initializing_formals

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dartssh2/dartssh2.dart' as ssh2;
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'backup_api.dart';
import 'backup_sync_api.dart';
import 'easytier/native_easytier_api.dart';
import 'file_store_base.dart';
import 'ftp/dart_ftp_api.dart';
import 's3/dart_s3_api.dart';
import 'sftp/dart_sftp_api.dart';
import 'ssh/dart_ssh_api.dart';
import 'stub_engine.dart';
import 'transfers/dart_transfers_api.dart';
import 'webdav/dart_webdav_api.dart';
import '../db/database.dart';
import '../db/host_repository.dart';
import '../db/repositories.dart';
import '../db/rows.dart';
import '../domain/enums.dart';

/// 真实 Dart 引擎：SQLite 数据层 + dartssh2 SSH/SFTP + ftpconnect FTP/FTPS
/// + 传输 + .wspbak 备份。
///
/// 创建时打开（或创建）磁盘库文件，初始化 schema 与默认分组；
/// 备份能力通过 [DartBackupApi] / [DartBackupSyncApi] 提供真实实现。
class DartEngineApi implements EngineApi, FtpEngineApi {
  DartEngineApi._({
    required DatabaseService dbService,
    required String dbPath,
    required SshApi sshApi,
    required SftpApi sftpApi,
    required FtpApi ftpApi,
    required S3Api s3Api,
    required WebdavApi webdavApi,
    required TransfersApi transfersApi,
    required EasyTierApi easytierApi,
  }) : _dbService = dbService,
       _dbPath = dbPath {
    hosts = _DartHostsApi(_dbService);
    credentials = _DartCredentialsApi(_dbService);
    trustedHosts = _DartTrustedHostsApi(_dbService);
    settings = _DartSettingsApi(_dbService);
    ssh = sshApi;
    sftp = sftpApi;
    ftp = ftpApi;
    s3 = s3Api;
    webdav = webdavApi;
    transfers = transfersApi;
    backup = DartBackupApi(_dbService, _dbPath);
    backupSync = DartBackupSyncApi(_dbService, _dbPath);
    easytier = easytierApi;
  }

  /// 创建引擎实例。
  ///
  /// [dataDir] 为 App 数据目录（`getApplicationDocumentsDirectory()`）。
  /// 库文件落在 `{dataDir}/winssh-pro.db`（与桌面端同路径格式，§6.1）。
  /// 打不开磁盘库时退回内存库（应用可用但重启后数据丢失，界面应提醒一次）。
  static Future<DartEngineApi> create({String? dataDir}) async {
    final dir = dataDir ?? (await getApplicationDocumentsDirectory()).path;
    final dbPath = '$dir/winssh-pro.db';

    // 确保目录存在
    await Directory(dir).create(recursive: true);

    final dbService = DatabaseService.openWithFallback(dbPath);
    dbService.ensureDefaultGroup();

    final sshApi = DartSshApi(dbService);
    final ftpApi = DartFtpApi();
    return DartEngineApi._(
      dbService: dbService,
      dbPath: dbService.persistent ? dbPath : '',
      sshApi: sshApi,
      sftpApi: DartSftpApi(sshApi),
      ftpApi: ftpApi,
      s3Api: const DartS3Api(),
      webdavApi: const DartWebdavApi(),
      transfersApi: DartTransfersApi(sshApi, ftp: ftpApi),
      easytierApi: NativeEasyTierApi(),
    );
  }

  final DatabaseService _dbService;
  final String _dbPath;

  @override
  late final HostsApi hosts;
  @override
  late final CredentialsApi credentials;
  @override
  late final TrustedHostsApi trustedHosts;
  @override
  late final SettingsApi settings;
  @override
  late final SshApi ssh;
  @override
  late final SftpApi sftp;
  @override
  late final FtpApi ftp;
  @override
  late final S3Api s3;
  @override
  late final WebdavApi webdav;
  @override
  late final TransfersApi transfers;
  @override
  late final BackupApi backup;
  @override
  late final BackupSyncApi backupSync;
  @override
  late final EasyTierApi easytier;

  /// 库文件是否持久化在磁盘上（内存库时为 false）。
  bool get persistent => _dbService.persistent;

  /// 供测试注入：使用指定路径的库文件；协议面保持内存占位实现
  /// （widget/单元测试不触网）。真实协议面由 [create] 提供。
  static DartEngineApi forTest({required String dbPath}) {
    final dbService = DatabaseService.openOnDisk(dbPath);
    dbService.ensureDefaultGroup();
    final stub = StubEngine(fileStore: MemoryFileStore());
    return DartEngineApi._(
      dbService: dbService,
      dbPath: dbPath,
      sshApi: stub.ssh,
      sftpApi: stub.sftp,
      ftpApi: stub.ftp,
      s3Api: stub.s3,
      webdavApi: stub.webdav,
      transfersApi: stub.transfers,
      easytierApi: stub.easytier,
    );
  }
}

// ════════════════════════════════════════════════════════════════
// hosts 表：基于 HostRepository 的真实实现
// ════════════════════════════════════════════════════════════════

class _DartHostsApi implements HostsApi {
  _DartHostsApi(this._dbService);

  final DatabaseService _dbService;

  HostRepository get _repo => HostRepository(_dbService.db);

  @override
  Future<List<HostRow>> list() async {
    return _repo.list().map((r) => HostRow.fromRecord(r)).toList();
  }

  @override
  Future<HostRow> create(HostRow draft) async {
    final id = draft.id.isEmpty ? _generateId() : draft.id;
    final record = draft.toRecord().copyWith(id: id);
    _repo.insert(record);
    return HostRow.fromRecord(_repo.getById(id)!);
  }

  @override
  Future<void> update(HostRow row) async {
    final record = row.toRecord();
    final existing = _repo.getById(record.id);
    if (existing == null) {
      throw StateError('unknown host: ${record.id}');
    }
    // 保留 HostRow 未展开编辑的桌面端专属列（forwards / jump_host_id / 各协议 settings 等），
    // 确保移动端编辑与桌面端 .wspbak 往返无损。
    final merged = existing.copyWith(
      groupId: record.groupId,
      name: record.name,
      user: record.user,
      hostname: record.hostname,
      port: record.port,
      platform: record.platform,
      sortOrder: record.sortOrder,
      kind: record.kind,
      authMethod: record.authMethod,
      password: record.password,
      keyContent: record.keyContent,
      keyPassphrase: record.keyPassphrase,
      tags: record.tags,
      proxy: record.proxy,
      easytierSettings: record.easytierSettings,
      s3Settings: record.s3Settings,
      ftpSettings: record.ftpSettings,
      webdavSettings: record.webdavSettings,
      favorites: record.favorites,
      terminalScheme: record.terminalScheme,
      monitorIntervalSecs: record.monitorIntervalSecs,
      statusIntervalSecs: record.statusIntervalSecs,
      passthrough: {...existing.passthrough, ...record.passthrough},
    );
    _repo.update(merged);
  }

  @override
  Future<void> remove(String id) async {
    _repo.delete(id);
  }

  @override
  Future<List<HostGroup>> groups() async {
    final groupRepo = HostGroupRepository(_dbService.db);
    return groupRepo.list().map(HostGroup.fromRow).toList();
  }

  @override
  Future<HostGroup> createGroup(String name) async {
    final groupRepo = HostGroupRepository(_dbService.db);
    // sort_order 取当前最大值 + 1，新分组排在最后（与桌面端一致）。
    final existing = groupRepo.list();
    final maxSort = existing.isEmpty
        ? 0
        : existing.map((g) => g.sortOrder).reduce((a, b) => a > b ? a : b);
    final id = groupRepo.insert(name, sortOrder: maxSort + 1);
    return HostGroup.fromRow(groupRepo.getById(id)!);
  }

  @override
  Future<void> renameGroup(int id, String name) async {
    final groupRepo = HostGroupRepository(_dbService.db);
    final existing = groupRepo.getById(id);
    if (existing == null) return;
    groupRepo.update(
      HostGroupRow(id: id, name: name, sortOrder: existing.sortOrder),
    );
  }

  @override
  Future<void> deleteGroup(int id, {bool deleteHosts = false}) async {
    final groupRepo = HostGroupRepository(_dbService.db);
    if (!deleteHosts) {
      // 保留主机：迁到第一个其他分组（与 groups() 同排序），再删分组
      // （外键 CASCADE 不会触发）。无处可迁时调用方应已强制 deleteHosts。
      final target = groupRepo.list().firstWhere(
        (g) => g.id != id,
        orElse: () => groupRepo.getById(id)!,
      );
      _repo.moveToGroup(id, target.id);
    }
    // deleteHosts = true 时直接删分组，外键 CASCADE 连带删组内主机。
    groupRepo.delete(id);
  }

  static int _idSeq = 0;

  String _generateId() {
    final ts = DateTime.now().millisecondsSinceEpoch;
    return 'h$ts-${_idSeq++}';
  }
}

// ════════════════════════════════════════════════════════════════
// credentials 表：基于 CredentialRepository 的真实实现
// ════════════════════════════════════════════════════════════════

class _DartCredentialsApi implements CredentialsApi {
  _DartCredentialsApi(this._dbService);

  final DatabaseService _dbService;

  CredentialRepository get _repo => CredentialRepository(_dbService.db);

  @override
  Future<List<CredentialEntry>> list() async {
    return _repo.list().map(CredentialEntry.fromRow).toList();
  }

  @override
  Future<ImportedKey> importKey(
    String name,
    String pem, {
    String? passphrase,
  }) async {
    if (!pem.contains('-----BEGIN') || !pem.contains('PRIVATE KEY-----')) {
      throw const FormatException('不是有效的私钥文件');
    }

    final List<ssh2.SSHKeyPair> pairs;
    try {
      pairs = ssh2.SSHKeyPair.fromPem(
        pem,
        (passphrase == null || passphrase.isEmpty) ? null : passphrase,
      );
    } on ssh2.SSHKeyDecryptError catch (e) {
      throw FormatException(
        e.message.toLowerCase().contains('encrypted') ? '私钥已加密，需要口令' : '私钥口令错误',
      );
    } on ssh2.SSHKeyDecodeError {
      throw const FormatException('不是有效的私钥文件');
    } on FormatException {
      throw const FormatException('不是有效的私钥文件');
    } on UnsupportedError {
      throw const FormatException('不支持的私钥格式');
    }
    if (pairs.isEmpty) throw const FormatException('不是有效的私钥文件');

    final key = pairs.first;
    final algorithm = _algorithmOf(key.name);
    final encrypted = ssh2.SSHKeyPair.isEncryptedPem(pem);
    // 与桌面端 `key.fingerprint(Sha256)` / `ssh-keygen -lf` 同口径：
    // 公钥 wire 字节的 SHA256，标准 base64 去 padding（不是私钥文本的哈希）。
    final digest = sha256.convert(key.toPublicKey().encode());
    final fingerprint =
        'SHA256:${base64.encode(digest.bytes).replaceAll('=', '')}';
    final id = _generateId();

    final row = CredentialRow(
      id: id,
      name: name,
      kind: CredentialKind.privateKey,
      algorithm: algorithm,
      privateKey: pem,
      passphrase: passphrase ?? '',
      fingerprint: fingerprint,
      createdAt: _nowStr(),
      updatedAt: _nowStr(),
    );
    _repo.insert(row);

    return ImportedKey(
      id: id,
      algorithm: algorithm.asStr,
      fingerprint: fingerprint,
      encrypted: encrypted,
    );
  }

  @override
  Future<String> getPem(String id) async {
    final pem = _repo.getPem(id);
    if (pem.isEmpty) {
      throw StateError('unknown credential or not a private key: $id');
    }
    return pem;
  }

  @override
  Future<void> rename(String id, String name) async {
    final existing = _repo.getById(id);
    if (existing == null) {
      throw StateError('unknown credential: $id');
    }
    _repo.update(existing.copyWith(name: name, updatedAt: _nowStr()));
  }

  @override
  Future<void> remove(String id) async {
    _repo.delete(id);
  }

  // ── 内部 ──────────────────────────────────────────────────

  String _generateId() {
    final ts = DateTime.now().millisecondsSinceEpoch;
    return 'c$ts';
  }

  /// 私钥算法 → 界面三档（P-256/P-521 等界面外档位按 Ed25519 展示，
  /// 与导入前默认档一致；连接仍按真实算法工作）。
  static KeyAlgorithm _algorithmOf(String keyType) => switch (keyType) {
    'ssh-rsa' => KeyAlgorithm.rsa4096,
    'ecdsa-sha2-nistp384' => KeyAlgorithm.ecdsaP384,
    _ => KeyAlgorithm.ed25519,
  };

  String _nowStr() {
    final now = DateTime.now();
    return '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}:'
        '${now.second.toString().padLeft(2, '0')}';
  }
}

// ════════════════════════════════════════════════════════════════
// trusted_hosts 表：基于 TrustedHostRepository 的真实实现
// ════════════════════════════════════════════════════════════════

class _DartTrustedHostsApi implements TrustedHostsApi {
  _DartTrustedHostsApi(this._dbService);

  final DatabaseService _dbService;

  TrustedHostRepository get _repo => TrustedHostRepository(_dbService.db);

  @override
  Future<List<TrustedHostEntry>> list() async {
    return _repo.list().map(TrustedHostEntry.fromRow).toList();
  }

  @override
  Future<void> remove(String hostname, int port) async {
    _repo.delete(hostname, port);
  }
}

// ════════════════════════════════════════════════════════════════
// settings 表：基于 SettingsRepository 的真实实现
// ════════════════════════════════════════════════════════════════

class _DartSettingsApi implements SettingsApi {
  _DartSettingsApi(this._dbService);

  final DatabaseService _dbService;

  SettingsRepository get _repo => SettingsRepository(_dbService.db);

  @override
  Future<String?> get(String key) async {
    return _repo.get(key);
  }

  @override
  Future<void> set(String key, String value) async {
    _repo.set(key, value);
  }
}
