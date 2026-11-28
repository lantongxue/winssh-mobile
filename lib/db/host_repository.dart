/// `hosts` 表 Repository：完整 CRUD（design §6.2）。
///
/// 与桌面端 `HostService` / `HostRepository` 同语义：
/// - 列名、枚举字符串口径与桌面端逐字一致。
/// - JSON 列（forwards/proxy/tags/favorites/各 *_settings）出厂档写空串。
/// - 未知列经 HostRecord.passthrough 原样保留，绝不置空覆盖。
/// - 外键约束：删除主机连带删 command_history（CASCADE）。
library;

import 'package:sqlite3/sqlite3.dart';

import '../domain/models.dart';
import 'host_record.dart';

/// `hosts` 表的数据访问层。
class HostRepository {
  HostRepository(this._db);

  final Database _db;

  /// 列出所有主机，按 sort_order → name 排序。
  ///
  /// 用 `SELECT *` 确保桌面端未来新增的未知列也能读出来进 passthrough。
  List<HostRecord> list() {
    final rows = _db.select('SELECT * FROM hosts ORDER BY sort_order, name');
    return rows.map(HostRecord.fromRow).toList();
  }

  /// 按 id 取一条主机。不存在返回 null。
  ///
  /// 用 `SELECT *` 确保桌面端未来新增的未知列也能读出来进 passthrough。
  HostRecord? getById(String id) {
    final rows = _db.select('SELECT * FROM hosts WHERE id = ?', [id]);
    if (rows.isEmpty) return null;
    return HostRecord.fromRow(rows.first);
  }

  /// 按 group_id 列出主机。
  List<HostRecord> listByGroup(int groupId) {
    final rows = _db.select(
      'SELECT * FROM hosts WHERE group_id = ? ORDER BY sort_order, name',
      [groupId],
    );
    return rows.map(HostRecord.fromRow).toList();
  }

  /// 插入一条主机。id 由调用方分配（时间戳或 UUID）。
  ///
  /// passthrough 列（桌面端新增、App 尚不识别的）一并写入。
  void insert(HostRecord record) {
    final row = record.toRow();
    final cols = row.keys.toList();
    final placeholders = cols.map((_) => '?').join(', ');
    final colList = cols.join(', ');
    final values = cols.map((c) => row[c]).toList();
    _db.execute('INSERT INTO hosts ($colList) VALUES ($placeholders)', values);
  }

  /// 更新一条主机（整行覆盖）。
  ///
  /// 不存在的 id 会抛 SqliteException。
  void update(HostRecord record) {
    final row = record.toRow();
    final id = row['id'];
    final setCols = row.keys.where((c) => c != 'id').toList();
    final setClause = setCols.map((c) => '$c = ?').join(', ');
    final values = setCols.map((c) => row[c]).toList();
    values.add(id);
    _db.execute('UPDATE hosts SET $setClause WHERE id = ?', values);
  }

  /// 删除一条主机。外键 CASCADE 会连带删 command_history。
  void delete(String id) {
    _db.execute('DELETE FROM hosts WHERE id = ?', [id]);
  }

  /// 更新主机的转发规则（单独写 forwards 列）。
  ///
  /// 与桌面端 `update_forwards()` 同语义：转发是连上之后在对话框里加的，
  /// 不走整行覆盖。
  void updateForwards(String id, List<PortForward> forwards) {
    _db.execute('UPDATE hosts SET forwards = ? WHERE id = ?', [
      encodeForwards(forwards),
      id,
    ]);
  }

  /// 更新主机的 SFTP 收藏夹（单独写 favorites 列）。
  void updateFavorites(String id, List<String> favorites) {
    _db.execute('UPDATE hosts SET favorites = ? WHERE id = ?', [
      encodeFavorites(favorites),
      id,
    ]);
  }

  /// 更新主机的 shell_integration 标记。
  void updateShellIntegration(String id, bool enabled) {
    _db.execute('UPDATE hosts SET shell_integration = ? WHERE id = ?', [
      enabled ? 1 : 0,
      id,
    ]);
  }

  /// 更新主机的终端配色方案 id。
  void updateTerminalScheme(String id, String schemeId) {
    _db.execute('UPDATE hosts SET terminal_scheme = ? WHERE id = ?', [
      schemeId,
      id,
    ]);
  }

  /// 更新主机的监控采集间隔。
  void updateMonitorIntervals(String id, MonitorIntervals intervals) {
    _db.execute(
      'UPDATE hosts SET monitor_interval_secs = ?, status_interval_secs = ? '
      'WHERE id = ?',
      [intervals.monitorSecs, intervals.statusSecs, id],
    );
  }

  /// 获取下一条 sort_order（新增主机时用）。
  int nextSortOrder({int groupId = 1}) {
    final rows = _db.select(
      'SELECT COALESCE(MAX(sort_order), -1) + 1 AS next '
      'FROM hosts WHERE group_id = ?',
      [groupId],
    );
    return rows.first['next'] as int;
  }

  /// 把某分组下的所有主机迁到另一个分组（删分组但保留主机时用）。
  ///
  /// 与桌面端「删分组可选保留主机」同语义：主机不随分组消失，迁到 [toGroupId]。
  void moveToGroup(int fromGroupId, int toGroupId) {
    _db.execute(
      'UPDATE hosts SET group_id = ? WHERE group_id = ?',
      [toGroupId, fromGroupId],
    );
  }
}
