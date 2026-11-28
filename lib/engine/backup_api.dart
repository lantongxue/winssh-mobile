/// `BackupApi` 的 Dart 实现：.wspbak 导出 / 导入预览 / 整库恢复。
///
/// 与桌面端 `backup` 模块同语义（design §6.5）：
/// - 导出：`VACUUM INTO` 一致性快照 → `encryptBackup` → 写临时文件 → 系统分享。
/// - 导入预览：`isEncrypted` 只读容器头 → `decryptBackup` → 打开快照 SQLite
///   读 hosts/credentials/trusted_hosts 行数 → 返回 `BackupSummary`。
/// - 整库恢复：解密 → 校验 SQLite 魔数 → 待恢复文件落盘并完整校验（能打开、
///   结构完整、建表/迁移跑得通）→ 旧库加时间戳后缀保留 → 原子换库 → 重连。
///   任何一步失败都不动主库；换库后失败则回滚旧库，App 不会因一次失败的恢复而瘫掉。
///
/// 与桌面端 `restore_backup` 的差异只在落地方式：桌面写 `winssh-pro.db.restored`
/// 待下次启动生效，App 没有重启入口，所以校验通过后原地换库（同样先校验再碰主库）。
///
/// 不复用 Rust 代码；加密走 pointycastle（`wspbak.dart`）。
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import 'api.dart';
import '../db/database.dart';
import '../db/wspbak.dart';

class DartBackupApi implements BackupApi {
  DartBackupApi(this._dbService, this._dbPath, {String? tempDir})
    : _tempDirOverride = tempDir;

  /// 数据库服务（持有当前连接）。
  final DatabaseService _dbService;

  /// 当前库文件磁盘路径（内存库时为空串）。
  final String _dbPath;

  /// 临时目录覆盖（测试注入）。
  final String? _tempDirOverride;

  @override
  Future<BackupExport> export({String? password}) async {
    final tempDir = _tempDirOverride ?? (await getTemporaryDirectory()).path;
    final snapshotPath = '$tempDir/winssh_snapshot_${_timestampForFile()}.db';

    // 1. WAL checkpoint 后 VACUUM INTO 一致性快照
    final Uint8List rawDb;
    try {
      _dbService.walCheckpointTruncate();
      _dbService.vacuumInto(snapshotPath);
      rawDb = Uint8List.fromList(await File(snapshotPath).readAsBytes());
    } on Exception catch (e) {
      throw EngineException('创建数据库快照失败: ${_describe(e)}');
    } finally {
      // 清理临时快照（成功失败都删；失败时的残留不值得留着占空间）
      try {
        final snapshot = File(snapshotPath);
        if (await snapshot.exists()) await snapshot.delete();
      } catch (_) {}
    }

    // 2. 加密 / 裸打包
    final payload = encryptBackup(rawDb, password);

    // 3. 写 .wspbak 文件
    final fileName = 'winssh_backup_${_timestampForFile()}.wspbak';
    final outPath = '$tempDir/$fileName';
    try {
      await File(outPath).writeAsBytes(payload, flush: true);
    } on FileSystemException catch (e) {
      throw EngineException('写入备份文件失败: ${e.message}');
    }

    return BackupExport(path: outPath, size: payload.length);
  }

  @override
  Future<bool> isEncrypted(String path) async {
    return isBackupEncrypted(await _readPayload(path));
  }

  @override
  Future<BackupSummary> inspect(String path, {String? password}) async {
    final payload = await _readPayload(path);
    final rawDb = _decrypt(payload, password);
    _ensureSqlite(rawDb);
    return _summarize(rawDb, isBackupEncrypted(payload));
  }

  @override
  Future<void> restore(String path, {String? password}) async {
    if (_dbPath.isEmpty) {
      throw const EngineException('当前使用内存库，无法恢复备份。请重启应用后再试。');
    }

    // 1. 读包、解密、校验。任何一步失败都不碰主库
    //    （与桌面端先写 .restored、启动时才置换同思路）。
    final rawDb = _decrypt(await _readPayload(path), password);
    _ensureSqlite(rawDb);

    final stamp = _timestampForFile();
    final stagedPath = '$_dbPath.restored_$stamp';
    final staged = File(stagedPath);

    // 2. 待恢复文件先落盘并完整校验：能打开、结构完整、建表/迁移跑得通，
    //    才允许替换主库。校验不过时主库原样不动。
    try {
      await staged.writeAsBytes(rawDb, flush: true);
    } on FileSystemException catch (e) {
      try {
        await staged.delete();
      } catch (_) {}
      throw EngineException('写入待恢复数据库失败: ${e.message}');
    }
    try {
      _validateDatabase(stagedPath);
    } catch (e) {
      try {
        await staged.delete();
      } catch (_) {}
      if (e is EngineException) rethrow;
      throw EngineException('备份数据库校验失败: ${_describe(e)}');
    }

    // 3. 关掉旧连接，清掉旧库的 WAL/SHM，旧库改名保留，
    //    待恢复文件原子顶上去（同目录 rename）。与桌面端换库时的清理同口径。
    final oldBackupPath = '$_dbPath.bak_$stamp';
    var oldRenamed = false;
    var applied = false;
    _dbService.close();
    try {
      await _removeSidecars();
      final oldFile = File(_dbPath);
      if (await oldFile.exists()) {
        await oldFile.rename(oldBackupPath);
        oldRenamed = true;
      }
      await staged.rename(_dbPath);
      applied = true;

      final newDb = DatabaseService.openOnDisk(_dbPath);
      newDb.ensureDefaultGroup();
      // 替换 _dbService 内部连接
      _dbService.reattach(newDb);
    } catch (e) {
      // 4. 换库失败：旧库放回原位并重连，App 不因一次失败的恢复而瘫掉。
      await _rollbackSwap(
        oldBackupPath: oldRenamed ? oldBackupPath : null,
        applied: applied,
      );
      if (e is EngineException) rethrow;
      throw EngineException('恢复备份失败: ${_describe(e)}');
    }
  }

  // ── 内部 ──────────────────────────────────────────────────

  /// 读取备份文件；文件系统错误统一成引擎文案（UI 直接 toast）。
  Future<Uint8List> _readPayload(String path) async {
    try {
      return Uint8List.fromList(await File(path).readAsBytes());
    } on FileSystemException catch (e) {
      throw EngineException('读取备份文件失败: ${e.message}');
    }
  }

  /// 解密容器；格式/口令错误统一成引擎文案。
  ///
  /// UI 的密码重试分支按 [EngineException] 的消息识别解密类错误，
  /// 这里不能把 `FormatException` 原样漏出去（会落进兜底「操作失败」）。
  Uint8List _decrypt(Uint8List payload, String? password) {
    try {
      return decryptBackup(payload, password);
    } on FormatException catch (e) {
      throw EngineException(e.message);
    }
  }

  /// 解密/解包后的字节必须是 SQLite 数据库（桌面端同款校验）。
  void _ensureSqlite(Uint8List bytes) {
    var ok = bytes.length >= sqliteMagic.length;
    for (var i = 0; ok && i < sqliteMagic.length; i++) {
      ok = bytes[i] == sqliteMagic[i];
    }
    if (!ok) {
      throw const EngineException('解密或提取后的文件不是有效的 SQLite 数据库');
    }
  }

  /// 打开待恢复库做完整校验：建表/迁移幂等跑一遍 + `integrity_check`。
  ///
  /// 校验在独立连接上进行，不碰当前主库；校验会补齐 App 侧缺的表/列，
  /// 让随后顶上去的库直接可用。
  void _validateDatabase(String path) {
    DatabaseService? service;
    try {
      service = DatabaseService.openOnDisk(path);
      final result = service.db.select('PRAGMA integrity_check');
      final verdict = result.isEmpty ? '' : '${result.first.values.first}';
      if (verdict != 'ok') {
        throw EngineException('备份数据库校验失败: $verdict');
      }
    } on EngineException {
      rethrow;
    } on SqliteException catch (e) {
      throw EngineException('备份数据库校验失败: ${e.message}');
    } finally {
      service?.close();
    }
  }

  /// 换库失败时回滚：删掉已顶上去的新库，旧库从 `.bak_` 放回原位并重连。
  Future<void> _rollbackSwap({
    required String? oldBackupPath,
    required bool applied,
  }) async {
    try {
      if (applied) {
        await _removeSidecars();
        try {
          await File(_dbPath).delete();
        } catch (_) {}
      }
      if (oldBackupPath != null) {
        final backup = File(oldBackupPath);
        if (await backup.exists()) {
          try {
            await File(_dbPath).delete();
          } catch (_) {}
          await backup.rename(_dbPath);
        }
      }
      if (await File(_dbPath).exists()) {
        final recovered = DatabaseService.openOnDisk(_dbPath);
        recovered.ensureDefaultGroup();
        _dbService.reattach(recovered);
      }
    } catch (_) {
      // 回滚都失败时只能保持原样（旧库至少还在 .bak_ 里），
      // 把原始错误交给上层提示用户。
    }
  }

  /// 删除主库的 WAL/SHM/回滚日志旁文件（换库前，旧连接已关闭）。
  Future<void> _removeSidecars() async {
    for (final suffix in const ['-wal', '-shm', '-journal']) {
      try {
        final sidecar = File('$_dbPath$suffix');
        if (await sidecar.exists()) await sidecar.delete();
      } catch (_) {
        // 旁文件删不掉不阻断换库：SQLite 打开时会按自身头部校验处理。
      }
    }
  }

  /// 从快照字节中统计 hosts / credentials / trusted_hosts 行数。
  BackupSummary _summarize(Uint8List rawDb, bool encrypted) {
    final tmpPath =
        '${Directory.systemTemp.path}/winssh_inspect_${_timestampForFile()}.db';
    File(tmpPath).writeAsBytesSync(rawDb);

    Database? db;
    try {
      db = sqlite3.open(tmpPath);
      final hosts = _countRows(db, 'hosts');
      final credentials = _countRows(db, 'credentials');
      final trustedHosts = _countRows(db, 'trusted_hosts');
      return BackupSummary(
        hosts: hosts,
        credentials: credentials,
        trustedHosts: trustedHosts,
        encrypted: encrypted,
      );
    } on SqliteException catch (e) {
      throw EngineException('备份数据库校验失败: ${e.message}');
    } finally {
      db?.dispose();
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

  /// 异常 → 一行人话（与桌面端 `{e:#}` 同用途）。
  static String _describe(Object e) => switch (e) {
    FormatException(:final message) => message,
    SqliteException(:final message) => message,
    FileSystemException(:final message) => message,
    _ => e.toString(),
  };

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
