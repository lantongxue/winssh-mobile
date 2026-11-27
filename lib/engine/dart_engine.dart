/// Dart 引擎聚合实现：基于 sqlite3 的真实数据层 + 已实现的
/// `DartBackupApi` / `DartBackupSyncApi`（design §3.5 / §6.5）。
///
/// hosts / credentials / trusted_hosts / settings 走磁盘 SQLite（与桌面端
/// 同一 schema，§6.2），备份走真实的 `.wspbak` 导出/导入/恢复。
///
/// SSH / SFTP / Transfers 委托给占位实现（dartssh2 接入是独立里程碑），
/// 数据持久化已先行落地——用户添加的主机会落盘、备份能导出/导入。
library;

// ignore_for_file: prefer_initializing_formals

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'backup_api.dart';
import 'backup_sync_api.dart';
import 'file_store_base.dart';
import 'stub_engine.dart';
import '../db/database.dart';
import '../db/host_repository.dart';
import '../db/repositories.dart';
import '../db/rows.dart';
import '../domain/enums.dart';

/// 真实 Dart 引擎：SQLite 数据层 + .wspbak 备份 + 占位 SSH/SFTP/传输。
///
/// 创建时打开（或创建）磁盘库文件，初始化 schema 与默认分组；
/// 备份能力通过 [DartBackupApi] / [DartBackupSyncApi] 提供真实实现。
class DartEngineApi implements EngineApi {
  DartEngineApi._({
    required DatabaseService dbService,
    required String dbPath,
    required StubEngine stub,
  }) : _dbService = dbService,
       _dbPath = dbPath,
       _stub = stub {
    hosts = _DartHostsApi(_dbService);
    credentials = _DartCredentialsApi(_dbService);
    trustedHosts = _DartTrustedHostsApi(_dbService);
    settings = _DartSettingsApi(_dbService);
    ssh = _stub.ssh;
    sftp = _stub.sftp;
    transfers = _stub.transfers;
    backup = DartBackupApi(_dbService, _dbPath);
    backupSync = DartBackupSyncApi(_dbService, _dbPath);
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

    // 占位引擎用于 SSH/SFTP/传输（dartssh2 接入后替换）
    final stub = StubEngine();

    return DartEngineApi._(
      dbService: dbService,
      dbPath: dbService.persistent ? dbPath : '',
      stub: stub,
    );
  }

  final DatabaseService _dbService;
  final String _dbPath;
  final StubEngine _stub;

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
  late final TransfersApi transfers;
  @override
  late final BackupApi backup;
  @override
  late final BackupSyncApi backupSync;

  /// 库文件是否持久化在磁盘上（内存库时为 false）。
  bool get persistent => _dbService.persistent;

  /// 供测试注入：使用指定路径的库文件。
  static DartEngineApi forTest({required String dbPath}) {
    final dbService = DatabaseService.openOnDisk(dbPath);
    dbService.ensureDefaultGroup();
    final stub = StubEngine(fileStore: MemoryFileStore());
    return DartEngineApi._(dbService: dbService, dbPath: dbPath, stub: stub);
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
    _repo.update(record);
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

  String _generateId() {
    final ts = DateTime.now().millisecondsSinceEpoch;
    return 'h$ts';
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

    final algorithm = _detectAlgorithm(pem);
    final encrypted =
        pem.contains('ENCRYPTED') ||
        (passphrase != null && passphrase.isNotEmpty);
    final fingerprint = _computeFingerprint(pem);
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

  KeyAlgorithm _detectAlgorithm(String pem) {
    if (pem.contains('RSA')) return KeyAlgorithm.rsa4096;
    if (pem.contains('EC PRIVATE')) return KeyAlgorithm.ecdsaP384;
    return KeyAlgorithm.ed25519;
  }

  /// SHA256 指纹（与桌面端口径一致：Base64URL 无 padding）。
  String _computeFingerprint(String pem) {
    final digest = sha256.convert(utf8.encode(pem));
    final b64 = base64Url.encode(digest.bytes).replaceAll('=', '');
    return 'SHA256:$b64';
  }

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
