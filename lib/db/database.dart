/// SQLite 数据库服务：打开库文件、建表、迁移（design §6.2）。
///
/// 与桌面端 `winssh-db/src/lib.rs` 的 `connect()` 逐字对齐：
/// - `CREATE TABLE IF NOT EXISTS` 幂等建表（每次启动都跑一遍）。
/// - `ALTER TABLE ADD COLUMN` 迁移；`duplicate column name` 视为幂等成功。
/// - 外键约束打开（删分组连带删主机）。
/// - 单连接独占读写（本地几十行数据，串行足矣）。
///
/// 库文件路径：用户数据目录 `winssh-pro/winssh-pro.db`（与桌面端同路径格式）。
/// 打不开磁盘库时退回内存库（测试与兜底）。
library;

import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import 'schema.dart';

/// SQLite 数据库连接管理器。
///
/// 进程生命周期内只打开一次。所有 Repository 共用同一个 [Database] 实例
/// ——与桌面端 `AppDatabase` 同语义：各开一条连接的话磁盘库白白多一把写锁，
/// 退回内存库时每条连接更是独立的一座空库。
class DatabaseService {
  DatabaseService._(Database db, bool persistent)
      : _db = db,
        _persistent = persistent;

  /// 当前底层 sqlite3 Database 句柄（备份恢复后可能被替换）。
  Database _db;

  /// 库文件是否真的落在磁盘上。退回内存库时为 false。
  bool _persistent;

  /// 库文件是否持久化在磁盘上（退回内存库时为 false，界面应提醒一次）。
  bool get persistent => _persistent;

  /// 底层 sqlite3 Database 句柄。Repository 通过此属性执行 SQL。
  Database get db => _db;

  // ── 生命周期 ──────────────────────────────────────────────

  /// 在磁盘上打开（或创建）库文件。
  ///
  /// [dbPath] 为库文件的完整路径；父目录必须已存在。
  /// 打不开时抛 [SqliteException]——调用方应捕获并退回 [openInMemory]。
  static DatabaseService openOnDisk(String dbPath) {
    final db = sqlite3.open(dbPath);
    _initSchema(db);
    return DatabaseService._(db, true);
  }

  /// 打开内存库（测试与磁盘库打不开时的兜底）。
  ///
  /// 内存库的改动不留存，应用照常可用，但重启后丢失。
  static DatabaseService openInMemory() {
    final db = sqlite3.openInMemory();
    _initSchema(db);
    return DatabaseService._(db, false);
  }

  /// 尝试在磁盘上打开库文件；失败时退回内存库。
  ///
  /// 与桌面端 `app()` 的 `open_on_disk()` → `connect(None)` 兜底语义一致。
  static DatabaseService openWithFallback(String dbPath) {
    try {
      return openOnDisk(dbPath);
    } catch (e) {
      // 磁盘库打不开：退回内存库，改动不留存但应用可用。
      return openInMemory();
    }
  }

  /// 关闭库连接。进程退出前调用；测试中用于释放资源。
  void close() {
    _db.dispose();
  }

  /// 备份恢复后重新接入一个新的 [DatabaseService]（替换内部连接）。
  ///
  /// 备份恢复流程：关闭旧连接 → 旧库文件重命名保留 → 写入新库 →
  /// 重新打开并建表。调用本方法将 [other] 的底层句柄与持久化标记
  /// 转移到本实例，然后丢弃 [other]。
  ///
  /// 调用前应已关闭旧库文件并写入新库文件。
  void reattach(DatabaseService other) {
    _db.dispose();
    _db = other._db;
    _persistent = other._persistent;
    // 阻止 other 的 close() 再次 dispose
    other._db = _InvalidDatabase();
  }

  // ── 内部 ──────────────────────────────────────────────────

  /// 建表 + 迁移，与桌面端 `connect()` 中的流程逐字一致。
  static void _initSchema(Database db) {
    // 外键约束打开：删分组时连带删掉组内主机，不留悬空引用。
    db.execute('PRAGMA foreign_keys = ON');

    // 1. 建表（幂等，每次启动都跑一遍）。
    for (final statement in schemaStatements) {
      db.execute(statement);
    }

    // 2. 增量迁移（ADD COLUMN，已存在时 SQLite 报 duplicate column name）。
    for (final migration in migrationStatements) {
      try {
        db.execute(migration);
      } on SqliteException catch (e) {
        // 已存在的列是幂等成功，不算错；其余错误才冒泡。
        if (!isDuplicateColumnError(e.message)) {
          rethrow;
        }
      }
    }
  }

  // ── 便捷查询 ──────────────────────────────────────────────

  /// 确保默认分组存在（id=1 'Default'），仅在空表时补。
  /// 与桌面端 `ensure_default_group()` 同语义。
  void ensureDefaultGroup() {
    final result = db.select(
      "SELECT COUNT(*) AS c FROM host_groups WHERE id = 1",
    );
    final count = result.first['c'] as int;
    if (count == 0) {
      db.execute(
        "INSERT INTO host_groups (id, name, sort_order) VALUES (1, 'Default', 0)",
      );
    }
  }

  /// VACUUM INTO：一致性只读快照（备份用，design §6.5）。
  ///
  /// 与桌面端同：快照是一致性的，不阻塞写入。
  void vacuumInto(String targetPath) {
    // 转义路径中的单引号（SQL 字符串字面量）。
    final escaped = targetPath.replaceAll("'", "''");
    db.execute("VACUUM INTO '$escaped'");
  }

  /// WAL checkpoint TRUNCATE（备份前的兜底，确保所有 WAL 内容写回主库）。
  void walCheckpointTruncate() {
    db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
  }
}

/// 一个已关闭的 Database 占位——reattach 后防止旧引用 double-dispose。
class _InvalidDatabase implements Database {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw StateError('Database has been reattached and is no longer valid');
  }
}
