/// 其余各表 Repository：credentials / trusted_hosts / command_history /
/// settings / host_groups / snippets 的 CRUD（design §6.2）。
///
/// 与桌面端各 Service / Repository 同语义：
/// - 列名、枚举字符串口径与桌面端逐字一致。
/// - 时间字符串 `YYYY-MM-DD HH:MM:SS`（与桌面端一致）。
/// - 未知列/表原样保留，不删不改。
library;

import 'package:sqlite3/sqlite3.dart';

import '../domain/enums.dart';
import '../domain/models.dart';
import 'rows.dart';

// ════════════════════════════════════════════════════════════════
// host_groups 表
// ════════════════════════════════════════════════════════════════

/// `host_groups` 表的数据访问层。
class HostGroupRepository {
  HostGroupRepository(this._db);

  final Database _db;

  /// 列出所有分组，按 sort_order 排序。
  List<HostGroupRow> list() {
    final rows = _db.select(
      'SELECT id, name, sort_order FROM host_groups ORDER BY sort_order, name',
    );
    return rows.map(HostGroupRow.fromRow).toList();
  }

  /// 按 id 取一条分组。
  HostGroupRow? getById(int id) {
    final rows = _db.select(
      'SELECT id, name, sort_order FROM host_groups WHERE id = ?',
      [id],
    );
    if (rows.isEmpty) return null;
    return HostGroupRow.fromRow(rows.first);
  }

  /// 插入一条分组。id 自动分配（INTEGER PRIMARY KEY）。
  int insert(String name, {int sortOrder = 0}) {
    _db.execute(
      'INSERT INTO host_groups (name, sort_order) VALUES (?, ?)',
      [name, sortOrder],
    );
    // SQLite last_insert_rowid() 返回自增主键。
    final rows = _db.select('SELECT last_insert_rowid() AS id');
    return rows.first['id'] as int;
  }

  /// 更新分组名与排序。
  void update(HostGroupRow group) {
    _db.execute(
      'UPDATE host_groups SET name = ?, sort_order = ? WHERE id = ?',
      [group.name, group.sortOrder, group.id],
    );
  }

  /// 删除分组。外键 CASCADE 会连带删掉组内所有主机。
  void delete(int id) {
    _db.execute('DELETE FROM host_groups WHERE id = ?', [id]);
  }
}

// ════════════════════════════════════════════════════════════════
// credentials 表
// ════════════════════════════════════════════════════════════════

/// `credentials` 表的数据访问层。
///
/// 三档凭据（password / private_key / token）共用一张表，
/// 与桌面端 `CredentialService` 同语义：删凭据不牵动主机（无外键）。
class CredentialRepository {
  CredentialRepository(this._db);

  final Database _db;

  static const _columns = [
    'id', 'name', 'kind', 'category', 'username', 'password', 'algorithm',
    'public_key', 'private_key', 'passphrase', 'fingerprint', 'token',
    'tags', 'notes', 'favorite', 'created_at', 'updated_at',
  ];

  /// 列出所有凭据，按 created_at 倒序（新建在前）。
  List<CredentialRow> list() {
    final colList = _columns.join(', ');
    final rows = _db.select(
      'SELECT $colList FROM credentials ORDER BY created_at DESC',
    );
    return rows.map(CredentialRow.fromRow).toList();
  }

  /// 按 id 取一条凭据。
  CredentialRow? getById(String id) {
    final colList = _columns.join(', ');
    final rows = _db.select(
      'SELECT $colList FROM credentials WHERE id = ?',
      [id],
    );
    if (rows.isEmpty) return null;
    return CredentialRow.fromRow(rows.first);
  }

  /// 插入一条凭据。id 由调用方分配。
  void insert(CredentialRow credential) {
    final row = credential.toRow();
    final cols = row.keys.toList();
    final placeholders = cols.map((_) => '?').join(', ');
    final colList = cols.join(', ');
    final values = cols.map((c) => row[c]).toList();
    _db.execute(
      'INSERT INTO credentials ($colList) VALUES ($placeholders)',
      values,
    );
  }

  /// 更新一条凭据（整行覆盖）。
  void update(CredentialRow credential) {
    final row = credential.toRow();
    final id = row['id'];
    final setCols = row.keys.where((c) => c != 'id').toList();
    final setClause = setCols.map((c) => '$c = ?').join(', ');
    final values = setCols.map((c) => row[c]).toList();
    values.add(id);
    _db.execute(
      'UPDATE credentials SET $setClause WHERE id = ?',
      values,
    );
  }

  /// 删除一条凭据。
  void delete(String id) {
    _db.execute('DELETE FROM credentials WHERE id = ?', [id]);
  }

  /// 只更新收藏标记。
  void updateFavorite(String id, bool favorite) {
    _db.execute(
      'UPDATE credentials SET favorite = ? WHERE id = ?',
      [favorite ? 1 : 0, id],
    );
  }

  /// 获取凭据里的 PEM 私钥本体（主机行存内容不存引用，桌面端语义）。
  /// kind 非 private_key 时返回空串。
  String getPem(String id) {
    final rows = _db.select(
      'SELECT private_key FROM credentials WHERE id = ?',
      [id],
    );
    if (rows.isEmpty) return '';
    return (rows.first['private_key'] ?? '').toString();
  }
}

// ════════════════════════════════════════════════════════════════
// trusted_hosts 表
// ════════════════════════════════════════════════════════════════

/// `trusted_hosts` 表的数据访问层。
///
/// hostname + port 联合唯一（与桌面端一致）。TOFU 记录（design §6.4）。
class TrustedHostRepository {
  TrustedHostRepository(this._db);

  final Database _db;

  static const _columns = [
    'id', 'hostname', 'port', 'key_type', 'fingerprint',
    'created_at', 'last_seen',
  ];

  /// 列出所有信任记录，按 last_seen 倒序。
  List<TrustedHostRow> list() {
    final colList = _columns.join(', ');
    final rows = _db.select(
      'SELECT $colList FROM trusted_hosts ORDER BY last_seen DESC',
    );
    return rows.map(TrustedHostRow.fromRow).toList();
  }

  /// 按 hostname:port 查找（联合唯一）。
  TrustedHostRow? findByHost(String hostname, int port) {
    final colList = _columns.join(', ');
    final rows = _db.select(
      'SELECT $colList FROM trusted_hosts WHERE hostname = ? AND port = ?',
      [hostname, port],
    );
    if (rows.isEmpty) return null;
    return TrustedHostRow.fromRow(rows.first);
  }

  /// 插入一条信任记录。id 由调用方分配。
  void insert(TrustedHostRow record) {
    final row = record.toRow();
    final cols = row.keys.toList();
    final placeholders = cols.map((_) => '?').join(', ');
    final colList = cols.join(', ');
    final values = cols.map((c) => row[c]).toList();
    _db.execute(
      'INSERT INTO trusted_hosts ($colList) VALUES ($placeholders)',
      values,
    );
  }

  /// 更新 last_seen（每次成功连接刷新）。
  void touchLastSeen(String hostname, int port, String lastSeen) {
    _db.execute(
      'UPDATE trusted_hosts SET last_seen = ? WHERE hostname = ? AND port = ?',
      [lastSeen, hostname, port],
    );
  }

  /// 更新指纹（密钥变更后用户显式确认替换）。
  void updateFingerprint(
    String hostname, int port, {
    required String keyType,
    required String fingerprint,
    required String lastSeen,
  }) {
    _db.execute(
      'UPDATE trusted_hosts SET key_type = ?, fingerprint = ?, last_seen = ? '
      'WHERE hostname = ? AND port = ?',
      [keyType, fingerprint, lastSeen, hostname, port],
    );
  }

  /// 删除一条信任记录（按 hostname:port）。
  void delete(String hostname, int port) {
    _db.execute(
      'DELETE FROM trusted_hosts WHERE hostname = ? AND port = ?',
      [hostname, port],
    );
  }
}

// ════════════════════════════════════════════════════════════════
// command_history 表
// ════════════════════════════════════════════════════════════════

/// `command_history` 表的数据访问层。
///
/// 挂在主机上（外键 hosts.id CASCADE），删主机连带删历史（design §6.2）。
class CommandHistoryRepository {
  CommandHistoryRepository(this._db);

  final Database _db;

  /// 列出某台主机的历史命令，按 created_at 倒序（最近在前）。
  /// [limit] 默认 100。
  List<CommandHistoryRow> listByHost(String hostId, {int limit = 100}) {
    final rows = _db.select(
      'SELECT id, host_id, command, exit_code, created_at '
      'FROM command_history WHERE host_id = ? '
      'ORDER BY created_at DESC LIMIT ?',
      [hostId, limit],
    );
    return rows.map(CommandHistoryRow.fromRow).toList();
  }

  /// 插入一条历史记录。id 由调用方分配。
  void insert(CommandHistoryRow record) {
    final row = record.toRow();
    _db.execute(
      'INSERT INTO command_history (id, host_id, command, exit_code, created_at) '
      'VALUES (?, ?, ?, ?, ?)',
      [
        row['id'],
        row['host_id'],
        row['command'],
        row['exit_code'],
        row['created_at'],
      ],
    );
  }

  /// 删除某台主机的全部历史。
  void deleteByHost(String hostId) {
    _db.execute(
      'DELETE FROM command_history WHERE host_id = ?',
      [hostId],
    );
  }

  /// 清空某台主机超过 [keepCount] 条的历史（保留最近的）。
  void prune(String hostId, int keepCount) {
    _db.execute(
      'DELETE FROM command_history WHERE host_id = ? AND id NOT IN '
      '(SELECT id FROM command_history WHERE host_id = ? '
      'ORDER BY created_at DESC LIMIT ?)',
      [hostId, hostId, keepCount],
    );
  }
}

// ════════════════════════════════════════════════════════════════
// settings 表（键值对）
// ════════════════════════════════════════════════════════════════

/// `settings` 表的数据访问层。
///
/// 键值对，值一律字符串。结构化自编码 JSON。
/// 沿用桌面端键名（`terminal.font` / `ui.theme` / `proxy.global` / `backup.config` 等），
/// App 专属键一律 `app.` 前缀。未知键原样保留。
class SettingsRepository {
  SettingsRepository(this._db);

  final Database _db;

  /// 读取一个键的值。不存在返回 null。
  String? get(String key) {
    final rows = _db.select(
      'SELECT value FROM settings WHERE key = ?',
      [key],
    );
    if (rows.isEmpty) return null;
    return (rows.first['value'] ?? '').toString();
  }

  /// 写入一个键值对（不存在则插入，存在则更新）。
  void set(String key, String value) {
    _db.execute(
      'INSERT INTO settings (key, value) VALUES (?, ?) '
      'ON CONFLICT(key) DO UPDATE SET value = excluded.value',
      [key, value],
    );
  }

  /// 删除一个键。
  void remove(String key) {
    _db.execute('DELETE FROM settings WHERE key = ?', [key]);
  }

  /// 列出所有键值对（调试 / 备份用）。
  List<SettingRow> list() {
    final rows = _db.select(
      'SELECT key, value FROM settings ORDER BY key',
    );
    return rows.map(SettingRow.fromRow).toList();
  }

  /// 判断一个键是否存在。
  bool contains(String key) {
    final rows = _db.select(
      'SELECT 1 FROM settings WHERE key = ? LIMIT 1',
      [key],
    );
    return rows.isNotEmpty;
  }
}

// ════════════════════════════════════════════════════════════════
// snippets 表
// ════════════════════════════════════════════════════════════════

/// `snippets` 表的数据访问层。
///
/// 与 hosts 无外键：一条片段发到哪台机器上是发的时候才决定的。
class SnippetRepository {
  SnippetRepository(this._db);

  final Database _db;

  static const _columns = [
    'id', 'title', 'category', 'command', 'description',
    'tags', 'variables', 'created_at', 'updated_at',
  ];

  /// 列出所有片段，按 created_at 倒序。
  List<SnippetRow> list() {
    final colList = _columns.join(', ');
    final rows = _db.select(
      'SELECT $colList FROM snippets ORDER BY created_at DESC',
    );
    return rows.map(SnippetRow.fromRow).toList();
  }

  /// 按 id 取一条片段。
  SnippetRow? getById(String id) {
    final colList = _columns.join(', ');
    final rows = _db.select(
      'SELECT $colList FROM snippets WHERE id = ?',
      [id],
    );
    if (rows.isEmpty) return null;
    return SnippetRow.fromRow(rows.first);
  }

  /// 插入一条片段。id 由调用方分配。
  void insert(SnippetRow snippet) {
    final row = snippet.toRow();
    final cols = row.keys.toList();
    final placeholders = cols.map((_) => '?').join(', ');
    final colList = cols.join(', ');
    final values = cols.map((c) => row[c]).toList();
    _db.execute(
      'INSERT INTO snippets ($colList) VALUES ($placeholders)',
      values,
    );
  }

  /// 更新一条片段（整行覆盖）。
  void update(SnippetRow snippet) {
    final row = snippet.toRow();
    final id = row['id'];
    final setCols = row.keys.where((c) => c != 'id').toList();
    final setClause = setCols.map((c) => '$c = ?').join(', ');
    final values = setCols.map((c) => row[c]).toList();
    values.add(id);
    _db.execute(
      'UPDATE snippets SET $setClause WHERE id = ?',
      values,
    );
  }

  /// 删除一条片段。
  void delete(String id) {
    _db.execute('DELETE FROM snippets WHERE id = ?', [id]);
  }
}
