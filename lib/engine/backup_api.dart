/// `BackupApi` 的 Dart 实现：.wspbak 导出 / 导入预览 / 整库恢复。
///
/// 与桌面端 `backup` 模块同语义（design §6.5）：
/// - 导出：`VACUUM INTO` 一致性快照 → `encryptBackup` → 写临时文件 → 系统分享。
/// - 导入预览：`isEncrypted` 只读容器头 → `decryptBackup` → 打开快照 SQLite
///   读 hosts/credentials/trusted_hosts 行数 → 返回 `BackupSummary`。
/// - 整库恢复：旧库加时间戳后缀保留 → 快照覆盖主库 → 重连。
///
/// 不复用 Rust 代码；加密走 pointycastle（`wspbak.dart`）。

import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import 'api.dart';
import '../db/database.dart';
import '../db/wspbak.dart';

class DartBackupApi implements BackupApi {
  DartBackupApi(
    this._dbService,
    this._dbPath, {
    String? tempDir,
  }) : _tempDirOverride = tempDir;

  /// 数据库服务（持有当前连接）。
  final DatabaseService _dbService;

  /// 当前库文件磁盘路径（内存库时为空串）。
  final String _dbPath;

  /// 临时目录覆盖（测试注入）。
  final String? _tempDirOverride;

  @override
  Future<BackupExport> export({String? password}) async {
    final tempDir =
        _tempDirOverride ?? (await getTemporaryDirectory()).path;
    final snapshotPath = '$tempDir/winssh_snapshot_${_timestampForFile()}.db';

    // 1. WAL checkpoint 后 VACUUM INTO 一致性快照
    _dbService.walCheckpointTruncate();
    _dbService.vacuumInto(snapshotPath);

    // 2. 读取快照字节
    final rawDb = await File(snapshotPath).readAsBytes();

    // 3. 加密 / 裸打包
    final payload = encryptBackup(rawDb, password);

    // 4. 写 .wspbak 文件
    final fileName = 'winssh_backup_${_timestampForFile()}.wspbak';
    final outPath = '$tempDir/$fileName';
    await File(outPath).writeAsBytes(payload);

    // 5. 清理临时快照
    try {
      await File(snapshotPath).delete();
    } catch (_) {}

    return BackupExport(path: outPath, size: payload.length);
  }

  @override
  Future<bool> isEncrypted(String path) async {
    final bytes = await File(path).readAsBytes();
    return isBackupEncrypted(Uint8List.fromList(bytes));
  }

  @override
  Future<BackupSummary> inspect(String path, {String? password}) async {
    final payload = Uint8List.fromList(await File(path).readAsBytes());
    final rawDb = decryptBackup(payload, password);
    return _summarize(rawDb, isBackupEncrypted(payload));
  }

  @override
  Future<void> restore(String path, {String? password}) async {
    if (_dbPath.isEmpty) {
      throw const EngineException('当前使用内存库，无法恢复备份。请重启应用后再试。');
    }

    final payload = Uint8List.fromList(await File(path).readAsBytes());
    final rawDb = decryptBackup(payload, password);

    // 关闭当前连接
    _dbService.close();

    // 旧库加时间戳后缀保留（桌面端同语义）
    final oldFile = File(_dbPath);
    if (await oldFile.exists()) {
      final backupPath = '$_dbPath.bak_${_timestampForFile()}';
      await oldFile.rename(backupPath);
    }

    // 写入新库
    await File(_dbPath).writeAsBytes(rawDb);

    // 重新打开并初始化 schema（建表幂等 + 迁移自动跑）
    final newDb = DatabaseService.openOnDisk(_dbPath);
    newDb.ensureDefaultGroup();
    // 替换 _dbService 内部连接
    _dbService.reattach(newDb);
  }

  // ── 内部 ──────────────────────────────────────────────────

  /// 从快照字节中统计 hosts / credentials / trusted_hosts 行数。
  BackupSummary _summarize(Uint8List rawDb, bool encrypted) {
    final tmpPath =
        '${Directory.systemTemp.path}/winssh_inspect_${_timestampForFile()}.db';
    File(tmpPath).writeAsBytesSync(rawDb);

    final db = sqlite3.open(tmpPath);
    try {
      final hosts = _countRows(db, 'hosts');
      final credentials = _countRows(db, 'credentials');
      final trustedHosts = _countRows(db, 'trusted_hosts');
      return BackupSummary(
        hosts: hosts,
        credentials: credentials,
        trustedHosts: trustedHosts,
        encrypted: encrypted,
      );
    } finally {
      db.dispose();
      try {
        File(tmpPath).deleteSync();
      } catch (_) {}
    }
  }

  int _countRows(Database db, String table) {
    try {
      final result = db.select('SELECT COUNT(*) AS c FROM $table');
      return result.first['c'] as int;
    } catch (_) {
      return 0;
    }
  }

  /// 当前时间戳（YYYYMMDD_HHMMSS 格式，用于文件名）。
  String _timestampForFile() {
    final now = DateTime.now();
    return '${now.year.toString().padLeft(4, '0')}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}'
        '_'
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}'
        '${now.second.toString().padLeft(2, '0')}';
  }
}
