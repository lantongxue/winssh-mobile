/// SQLite schema 镜像：与桌面端 `winssh-db/src/lib.rs` 的 SCHEMA + MIGRATIONS
/// 逐字一致（design §6.2）。
///
/// `CREATE TABLE IF NOT EXISTS` 幂等建表；`ALTER TABLE ADD COLUMN` 迁移在
/// SQLite 报 `duplicate column name` 时视为幂等成功。
///
/// 库文件路径：用户数据目录 `winssh-pro/winssh-pro.db`（与桌面端同路径格式）。
/// 未知表/列不删不改，备份往返不丢数据。
library;

/// 建表语句。与桌面端 `SCHEMA` 数组逐条对照。
const List<String> schemaStatements = [
  // ── host_groups ──
  'CREATE TABLE IF NOT EXISTS host_groups (\n'
      '    id         INTEGER PRIMARY KEY,\n'
      '    name       TEXT    NOT NULL UNIQUE,\n'
      '    sort_order INTEGER NOT NULL DEFAULT 0\n'
      ')',
  // ── hosts ──
  'CREATE TABLE IF NOT EXISTS hosts (\n'
      '    id           TEXT    PRIMARY KEY,\n'
      '    group_id     INTEGER NOT NULL REFERENCES host_groups(id) ON DELETE CASCADE,\n'
      '    name         TEXT    NOT NULL,\n'
      '    user         TEXT    NOT NULL,\n'
      '    hostname     TEXT    NOT NULL,\n'
      '    port         INTEGER NOT NULL DEFAULT 22,\n'
      '    platform     TEXT    NOT NULL DEFAULT \'\',\n'
      '    sort_order   INTEGER NOT NULL DEFAULT 0,\n'
      '    kind         TEXT    NOT NULL DEFAULT \'ssh\',\n'
      '    auth_method  TEXT    NOT NULL DEFAULT \'password\',\n'
      '    password     TEXT    NOT NULL DEFAULT \'\',\n'
      '    key_content  TEXT    NOT NULL DEFAULT \'\',\n'
      '    key_passphrase TEXT  NOT NULL DEFAULT \'\',\n'
      '    jump_host_id TEXT,\n'
      '    monitor_interval_secs INTEGER NOT NULL DEFAULT 3,\n'
      '    status_interval_secs  INTEGER NOT NULL DEFAULT 8,\n'
      '    forwards     TEXT    NOT NULL DEFAULT \'\',\n'
      '    tags         TEXT    NOT NULL DEFAULT \'\',\n'
      '    proxy        TEXT    NOT NULL DEFAULT \'\',\n'
      '    vnc_settings TEXT    NOT NULL DEFAULT \'\',\n'
      '    rdp_settings TEXT    NOT NULL DEFAULT \'\',\n'
      '    serial_settings TEXT NOT NULL DEFAULT \'\',\n'
      '    easytier_settings TEXT NOT NULL DEFAULT \'\',\n'
      '    s3_settings TEXT NOT NULL DEFAULT \'\',\n'
      '    ftp_settings TEXT NOT NULL DEFAULT \'\',\n'
      '    webdav_settings TEXT NOT NULL DEFAULT \'\',\n'
      '    shell_integration INTEGER NOT NULL DEFAULT 0,\n'
      '    favorites    TEXT    NOT NULL DEFAULT \'\',\n'
      '    sftp_settings TEXT   NOT NULL DEFAULT \'\',\n'
      '    terminal_scheme TEXT NOT NULL DEFAULT \'\'\n'
      ')',
  // ── credentials ──
  // 和 hosts 之间没有外键：主机存的是凭据的内容本身，不是指向这里的 id。
  'CREATE TABLE IF NOT EXISTS credentials (\n'
      '    id           TEXT    PRIMARY KEY,\n'
      '    name         TEXT    NOT NULL,\n'
      '    kind         TEXT    NOT NULL DEFAULT \'password\',\n'
      '    category     TEXT    NOT NULL DEFAULT \'\',\n'
      '    username     TEXT    NOT NULL DEFAULT \'\',\n'
      '    password     TEXT    NOT NULL DEFAULT \'\',\n'
      '    algorithm    TEXT    NOT NULL DEFAULT \'\',\n'
      '    public_key   TEXT    NOT NULL DEFAULT \'\',\n'
      '    private_key  TEXT    NOT NULL DEFAULT \'\',\n'
      '    passphrase   TEXT    NOT NULL DEFAULT \'\',\n'
      '    fingerprint  TEXT    NOT NULL DEFAULT \'\',\n'
      '    token        TEXT    NOT NULL DEFAULT \'\',\n'
      '    tags         TEXT    NOT NULL DEFAULT \'\',\n'
      '    notes        TEXT    NOT NULL DEFAULT \'\',\n'
      '    favorite     INTEGER NOT NULL DEFAULT 0,\n'
      '    created_at   TEXT    NOT NULL DEFAULT \'\',\n'
      '    updated_at   TEXT    NOT NULL DEFAULT \'\'\n'
      ')',
  // ── snippets ──
  'CREATE TABLE IF NOT EXISTS snippets (\n'
      '    id           TEXT    PRIMARY KEY,\n'
      '    title        TEXT    NOT NULL,\n'
      '    category     TEXT    NOT NULL DEFAULT \'docker\',\n'
      '    command      TEXT    NOT NULL DEFAULT \'\',\n'
      '    description  TEXT    NOT NULL DEFAULT \'\',\n'
      '    tags         TEXT    NOT NULL DEFAULT \'\',\n'
      '    variables    TEXT    NOT NULL DEFAULT \'\',\n'
      '    created_at   TEXT    NOT NULL DEFAULT \'\',\n'
      '    updated_at   TEXT    NOT NULL DEFAULT \'\'\n'
      ')',
  // ── ai_conversations ──（原样保留，App V1 不读写）
  'CREATE TABLE IF NOT EXISTS ai_conversations (\n'
      '    id           TEXT    PRIMARY KEY,\n'
      '    title        TEXT    NOT NULL,\n'
      '    host_id      TEXT    NOT NULL DEFAULT \'\',\n'
      '    model_id     TEXT    NOT NULL DEFAULT \'\',\n'
      '    thinking_effort TEXT NOT NULL DEFAULT \'\',\n'
      '    created_at   TEXT    NOT NULL DEFAULT \'\',\n'
      '    updated_at   TEXT    NOT NULL DEFAULT \'\'\n'
      ')',
  // ── ai_messages ──（原样保留）
  'CREATE TABLE IF NOT EXISTS ai_messages (\n'
      '    id              TEXT    PRIMARY KEY,\n'
      '    conversation_id TEXT    NOT NULL REFERENCES ai_conversations(id) ON DELETE CASCADE,\n'
      '    role            TEXT    NOT NULL DEFAULT \'assistant\',\n'
      '    kind            TEXT    NOT NULL DEFAULT \'text\',\n'
      '    content         TEXT    NOT NULL DEFAULT \'\',\n'
      '    command         TEXT    NOT NULL DEFAULT \'\',\n'
      '    output          TEXT    NOT NULL DEFAULT \'\',\n'
      '    session         TEXT    NOT NULL DEFAULT \'\',\n'
      '    status          TEXT    NOT NULL DEFAULT \'\',\n'
      '    created_at      TEXT    NOT NULL DEFAULT \'\',\n'
      '    tokens_per_sec  REAL,\n'
      '    model           TEXT    NOT NULL DEFAULT \'\'\n'
      ')',
  // ── ai_images ──（原样保留）
  'CREATE TABLE IF NOT EXISTS ai_images (\n'
      '    id          TEXT    PRIMARY KEY,\n'
      '    message_id  TEXT    NOT NULL REFERENCES ai_messages(id) ON DELETE CASCADE,\n'
      '    position    INTEGER NOT NULL DEFAULT 0,\n'
      '    media_type  TEXT    NOT NULL DEFAULT \'image/png\',\n'
      '    width       INTEGER NOT NULL DEFAULT 0,\n'
      '    height      INTEGER NOT NULL DEFAULT 0,\n'
      '    data        BLOB    NOT NULL\n'
      ')',
  'CREATE INDEX IF NOT EXISTS idx_ai_images_message\n'
      '    ON ai_images (message_id, position)',
  // ── command_history ──（挂在主机上，删主机连带删历史）
  'CREATE TABLE IF NOT EXISTS command_history (\n'
      '    id         TEXT    PRIMARY KEY,\n'
      '    host_id    TEXT    NOT NULL REFERENCES hosts(id) ON DELETE CASCADE,\n'
      '    command    TEXT    NOT NULL,\n'
      '    exit_code  INTEGER,\n'
      '    created_at TEXT    NOT NULL DEFAULT \'\'\n'
      ')',
  'CREATE INDEX IF NOT EXISTS idx_command_history_host\n'
      '    ON command_history (host_id, created_at DESC)',
  // ── settings ──（键值对，应用级偏好）
  'CREATE TABLE IF NOT EXISTS settings (\n'
      '    key   TEXT PRIMARY KEY,\n'
      '    value TEXT NOT NULL DEFAULT \'\'\n'
      ')',
  // ── trusted_hosts ──（known_hosts 的应用内等价物）
  'CREATE TABLE IF NOT EXISTS trusted_hosts (\n'
      '    id           TEXT    PRIMARY KEY,\n'
      '    hostname     TEXT    NOT NULL,\n'
      '    port         INTEGER NOT NULL DEFAULT 22,\n'
      '    key_type     TEXT    NOT NULL DEFAULT \'\',\n'
      '    fingerprint  TEXT    NOT NULL DEFAULT \'\',\n'
      '    created_at   TEXT    NOT NULL DEFAULT \'\',\n'
      '    last_seen    TEXT    NOT NULL DEFAULT \'\',\n'
      '    UNIQUE (hostname, port)\n'
      ')',
  // ── clash_subscriptions ──（原样保留，App V1 不读写）
  'CREATE TABLE IF NOT EXISTS clash_subscriptions (\n'
      '    id             TEXT    PRIMARY KEY,\n'
      '    name           TEXT    NOT NULL,\n'
      '    source_url     TEXT    NOT NULL DEFAULT \'\',\n'
      '    config_yaml    TEXT    NOT NULL DEFAULT \'\',\n'
      '    tag            TEXT    NOT NULL DEFAULT \'\',\n'
      '    color          TEXT    NOT NULL DEFAULT \'\',\n'
      '    upload_bytes   INTEGER,\n'
      '    download_bytes INTEGER,\n'
      '    total_bytes    INTEGER,\n'
      '    expire_date    TEXT,\n'
      '    created_at     TEXT    NOT NULL DEFAULT \'\',\n'
      '    updated_at     TEXT    NOT NULL DEFAULT \'\'\n'
      ')',
];

/// 增量迁移：针对已存在库文件的 `ADD COLUMN`。
/// 已存在时 SQLite 报 `duplicate column name`，视为幂等成功。
/// 与桌面端 `MIGRATIONS` 数组逐条对照。
const List<String> migrationStatements = [
  // ── hosts 表新增列 ──
  "ALTER TABLE hosts ADD COLUMN kind TEXT NOT NULL DEFAULT 'ssh'",
  "ALTER TABLE hosts ADD COLUMN auth_method TEXT NOT NULL DEFAULT 'password'",
  "ALTER TABLE hosts ADD COLUMN password TEXT NOT NULL DEFAULT ''",
  "ALTER TABLE hosts ADD COLUMN key_content TEXT NOT NULL DEFAULT ''",
  "ALTER TABLE hosts ADD COLUMN key_passphrase TEXT NOT NULL DEFAULT ''",
  'ALTER TABLE hosts ADD COLUMN jump_host_id TEXT',
  'ALTER TABLE hosts ADD COLUMN monitor_interval_secs INTEGER NOT NULL DEFAULT 3',
  'ALTER TABLE hosts ADD COLUMN status_interval_secs INTEGER NOT NULL DEFAULT 8',
  "ALTER TABLE hosts ADD COLUMN forwards TEXT NOT NULL DEFAULT ''",
  "ALTER TABLE hosts ADD COLUMN tags TEXT NOT NULL DEFAULT ''",
  "ALTER TABLE hosts ADD COLUMN proxy TEXT NOT NULL DEFAULT ''",
  "ALTER TABLE hosts ADD COLUMN vnc_settings TEXT NOT NULL DEFAULT ''",
  'ALTER TABLE hosts ADD COLUMN shell_integration INTEGER NOT NULL DEFAULT 0',
  "ALTER TABLE hosts ADD COLUMN rdp_settings TEXT NOT NULL DEFAULT ''",
  "ALTER TABLE hosts ADD COLUMN serial_settings TEXT NOT NULL DEFAULT ''",
  "ALTER TABLE hosts ADD COLUMN easytier_settings TEXT NOT NULL DEFAULT ''",
  "ALTER TABLE hosts ADD COLUMN s3_settings TEXT NOT NULL DEFAULT ''",
  "ALTER TABLE hosts ADD COLUMN ftp_settings TEXT NOT NULL DEFAULT ''",
  "ALTER TABLE hosts ADD COLUMN webdav_settings TEXT NOT NULL DEFAULT ''",
  // ── clash_subscriptions 卡片化 ──
  "ALTER TABLE clash_subscriptions ADD COLUMN tag TEXT NOT NULL DEFAULT ''",
  "ALTER TABLE clash_subscriptions ADD COLUMN color TEXT NOT NULL DEFAULT ''",
  'ALTER TABLE clash_subscriptions ADD COLUMN upload_bytes INTEGER',
  'ALTER TABLE clash_subscriptions ADD COLUMN download_bytes INTEGER',
  'ALTER TABLE clash_subscriptions ADD COLUMN total_bytes INTEGER',
  'ALTER TABLE clash_subscriptions ADD COLUMN expire_date TEXT',
  // ── clash_subscriptions 表单对齐 ──
  "ALTER TABLE clash_subscriptions ADD COLUMN user_agent TEXT NOT NULL DEFAULT ''",
  'ALTER TABLE clash_subscriptions ADD COLUMN auto_update_hours INTEGER NOT NULL DEFAULT 0',
  "ALTER TABLE clash_subscriptions ADD COLUMN notes TEXT NOT NULL DEFAULT ''",
  // ── ai_messages 输出速度 ──
  'ALTER TABLE ai_messages ADD COLUMN tokens_per_sec REAL',
  // ── SFTP 面板收藏夹 ──
  "ALTER TABLE hosts ADD COLUMN favorites TEXT NOT NULL DEFAULT ''",
  // ── SFTP 提权 ──
  "ALTER TABLE hosts ADD COLUMN sftp_settings TEXT NOT NULL DEFAULT ''",
  // ── 智能助手：对话绑定主机 ──
  "ALTER TABLE ai_conversations ADD COLUMN host_id TEXT NOT NULL DEFAULT ''",
  // ── 智能助手：多模型 ──
  "ALTER TABLE ai_conversations ADD COLUMN model_id TEXT NOT NULL DEFAULT ''",
  "ALTER TABLE ai_conversations ADD COLUMN thinking_effort TEXT NOT NULL DEFAULT ''",
  "ALTER TABLE ai_messages ADD COLUMN model TEXT NOT NULL DEFAULT ''",
  // ── 每主机终端配色 ──
  "ALTER TABLE hosts ADD COLUMN terminal_scheme TEXT NOT NULL DEFAULT ''",
];

/// 判断一条迁移错误是否为「列已存在」（幂等成功）。
bool isDuplicateColumnError(String message) =>
    message.contains('duplicate column name');
