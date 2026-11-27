//! 数据层：hosts / credentials / trusted_hosts / settings 四组读写。
//!
//! 硬规则（§6.2）：列名与桌面端逐字一致；App 不解析的列经 passthrough 原样
//! 透传，写回只 SET 已知列 + passthrough 列 —— 不在 SET 里的列（含未来新增、
//! BLOB 等无法字符串化的列）一律不碰，未知表更是从不读写。

use std::collections::HashMap;

use sea_orm::{ConnectionTrait, DatabaseBackend, DatabaseConnection, QueryResult, Statement, Value};

use crate::api::types::{
    CredentialEntry, EngineError, HostGroup, HostRow, ImportedKey, TrustedHostEntry,
};
use crate::engine::{next_id, timestamp};

/// hosts 表中映射到 HostRow 字段的列；其余列进 passthrough。
const HOST_FIELDS: &[&str] = &[
    "id",
    "group_id",
    "name",
    "user",
    "hostname",
    "port",
    "platform",
    "kind",
    "auth_method",
    "password",
    "key_content",
    "key_passphrase",
    "tags",
    "sort_order",
    "favorites",
];

fn sql(query: &str, values: Vec<Value>) -> Statement {
    Statement::from_sql_and_values(DatabaseBackend::Sqlite, query, values)
}

/// 动态单元格 → 字符串（TEXT 直读；INTEGER/REAL 转写；NULL/BLOB → None）。
/// BLOB 不进 passthrough：无法字符串化，写回时不碰即原样保留。
fn cell(row: &QueryResult, idx: usize) -> Option<String> {
    if let Ok(v) = row.try_get_by_index_nullable::<Option<String>>(idx) {
        return v;
    }
    if let Ok(v) = row.try_get_by_index_nullable::<Option<i64>>(idx) {
        return v.map(|n| n.to_string());
    }
    if let Ok(v) = row.try_get_by_index_nullable::<Option<f64>>(idx) {
        return v.map(|n| n.to_string());
    }
    None
}

fn row_map(row: &QueryResult) -> HashMap<String, String> {
    row.column_names()
        .into_iter()
        .enumerate()
        .filter_map(|(i, name)| cell(row, i).map(|v| (name, v)))
        .collect()
}

fn get(map: &HashMap<String, String>, key: &str) -> String {
    map.get(key).cloned().unwrap_or_default()
}

fn get_i64(map: &HashMap<String, String>, key: &str, default: i64) -> i64 {
    map.get(key)
        .and_then(|v| v.parse().ok())
        .unwrap_or(default)
}

/// tags JSON 列：空串 = 出厂档；解析失败容忍为空列表（不丢写回 —— tags 是已知列）。
fn decode_tags(raw: &str) -> Vec<String> {
    if raw.trim().is_empty() {
        return Vec::new();
    }
    serde_json::from_str::<Vec<String>>(raw).unwrap_or_default()
}

fn encode_tags(tags: &[String]) -> String {
    if tags.is_empty() {
        String::new()
    } else {
        serde_json::to_string(tags).unwrap_or_default()
    }
}

fn row_to_host(map: &HashMap<String, String>) -> HostRow {
    let passthrough = map
        .iter()
        .filter(|(k, _)| !HOST_FIELDS.contains(&k.as_str()))
        .map(|(k, v)| (k.clone(), v.clone()))
        .collect();
    HostRow {
        id: get(map, "id"),
        group_id: get_i64(map, "group_id", 1),
        name: get(map, "name"),
        user: get(map, "user"),
        hostname: get(map, "hostname"),
        port: get_i64(map, "port", 22),
        platform: get(map, "platform"),
        kind: get(map, "kind"),
        auth_method: get(map, "auth_method"),
        password: get(map, "password"),
        key_content: get(map, "key_content"),
        key_passphrase: get(map, "key_passphrase"),
        tags: decode_tags(&get(map, "tags")),
        sort_order: get_i64(map, "sort_order", 0),
        favorites: get(map, "favorites"),
        passthrough,
    }
}

/// 表的实际列集合（PRAGMA）：passthrough 写回只认真实存在的列，
/// 既是注入防线，也容忍会话期间 schema 演进。
async fn table_columns(
    conn: &DatabaseConnection,
    table: &str,
) -> Result<Vec<String>, EngineError> {
    let rows = conn
        .query_all_raw(sql(&format!("PRAGMA table_info({table})"), vec![]))
        .await?;
    Ok(rows.iter().filter_map(|r| cell(r, 1)).collect())
}

// ── hosts ─────────────────────────────────────────────────────

pub async fn ensure_default_group(conn: &DatabaseConnection) -> Result<(), EngineError> {
    let count: i64 = conn
        .query_one_raw(sql("SELECT COUNT(*) AS n FROM host_groups", vec![]))
        .await?
        .and_then(|r| cell(&r, 0))
        .and_then(|v| v.parse().ok())
        .unwrap_or(0);
    if count == 0 {
        conn.execute_raw(sql(
            "INSERT INTO host_groups (id, name, sort_order) VALUES (1, 'Default', 0)",
            vec![],
        ))
        .await?;
    }
    Ok(())
}

pub async fn hosts_list() -> Result<Vec<HostRow>, EngineError> {
    let conn = crate::engine::db::db().await;
    let rows = conn
        .query_all_raw(sql(
            "SELECT * FROM hosts ORDER BY sort_order ASC, rowid ASC",
            vec![],
        ))
        .await?;
    Ok(rows.iter().map(|r| row_to_host(&row_map(r))).collect())
}

pub async fn host_groups() -> Result<Vec<HostGroup>, EngineError> {
    let conn = crate::engine::db::db().await;
    let rows = conn
        .query_all_raw(sql(
            "SELECT id, name, sort_order FROM host_groups ORDER BY sort_order ASC, id ASC",
            vec![],
        ))
        .await?;
    Ok(rows
        .iter()
        .map(|r| {
            let map = row_map(r);
            HostGroup {
                id: get_i64(&map, "id", 0),
                name: get(&map, "name"),
                sort_order: get_i64(&map, "sort_order", 0),
            }
        })
        .collect())
}

/// 已知列 + passthrough 列的 (列名, 值) 序列（passthrough 经 PRAGMA 校验）。
fn host_writes(row: &HostRow, columns: &[String]) -> Vec<(String, Value)> {
    let mut writes: Vec<(String, Value)> = vec![
        ("group_id".into(), row.group_id.into()),
        ("name".into(), row.name.clone().into()),
        ("user".into(), row.user.clone().into()),
        ("hostname".into(), row.hostname.clone().into()),
        ("port".into(), row.port.into()),
        ("platform".into(), row.platform.clone().into()),
        ("kind".into(), row.kind.clone().into()),
        ("auth_method".into(), row.auth_method.clone().into()),
        ("password".into(), row.password.clone().into()),
        ("key_content".into(), row.key_content.clone().into()),
        ("key_passphrase".into(), row.key_passphrase.clone().into()),
        ("tags".into(), encode_tags(&row.tags).into()),
        ("sort_order".into(), row.sort_order.into()),
        ("favorites".into(), row.favorites.clone().into()),
    ];
    for (key, value) in &row.passthrough {
        if key != "id" && columns.iter().any(|c| c == key) {
            writes.push((key.clone(), value.clone().into()));
        }
    }
    writes
}

pub async fn hosts_create(draft: HostRow) -> Result<HostRow, EngineError> {
    let conn = crate::engine::db::db().await;
    let columns = table_columns(&conn, "hosts").await?;
    let id = if draft.id.is_empty() {
        next_id(
            if draft.name.is_empty() {
                &draft.hostname
            } else {
                &draft.name
            },
            "host",
        )
    } else {
        draft.id.clone()
    };
    // group_id 外键兜底：不存在时落到最小现有分组（空表先补默认分组）。
    let group_id = ensure_group_exists(&conn, draft.group_id).await?;
    let row = HostRow {
        id: id.clone(),
        group_id,
        ..draft
    };
    let mut writes = host_writes(&row, &columns);
    writes.insert(0, ("id".into(), id.into()));
    let cols = writes
        .iter()
        .map(|(c, _)| c.as_str())
        .collect::<Vec<_>>()
        .join(", ");
    let marks = vec!["?"; writes.len()].join(", ");
    let values: Vec<Value> = writes.into_iter().map(|(_, v)| v).collect();
    conn.execute_raw(sql(
        &format!("INSERT INTO hosts ({cols}) VALUES ({marks})"),
        values,
    ))
    .await?;
    Ok(row)
}

async fn ensure_group_exists(
    conn: &DatabaseConnection,
    group_id: i64,
) -> Result<i64, EngineError> {
    let exists = conn
        .query_one_raw(sql(
            "SELECT id FROM host_groups WHERE id = ?",
            vec![group_id.into()],
        ))
        .await?
        .is_some();
    if exists {
        return Ok(group_id);
    }
    ensure_default_group(conn).await?;
    let first = conn
        .query_one_raw(sql(
            "SELECT id FROM host_groups ORDER BY id ASC LIMIT 1",
            vec![],
        ))
        .await?
        .and_then(|r| cell(&r, 0))
        .and_then(|v| v.parse().ok())
        .unwrap_or(1);
    Ok(first)
}

pub async fn hosts_update(row: HostRow) -> Result<(), EngineError> {
    let conn = crate::engine::db::db().await;
    let columns = table_columns(&conn, "hosts").await?;
    let writes = host_writes(&row, &columns);
    let sets: Vec<String> = writes.iter().map(|(c, _)| format!("{c} = ?")).collect();
    let mut values: Vec<Value> = writes.into_iter().map(|(_, v)| v).collect();
    values.push(row.id.clone().into());
    let result = conn
        .execute_raw(sql(
            &format!("UPDATE hosts SET {} WHERE id = ?", sets.join(", ")),
            values,
        ))
        .await?;
    if result.rows_affected() == 0 {
        return Err(EngineError::msg(format!("unknown host: {}", row.id)));
    }
    Ok(())
}

pub async fn hosts_remove(id: &str) -> Result<(), EngineError> {
    let conn = crate::engine::db::db().await;
    // 行内凭据随行删除；command_history 外键级联；credentials 保险箱不牵动（桌面端语义）。
    conn.execute_raw(sql("DELETE FROM hosts WHERE id = ?", vec![id.into()]))
        .await?;
    Ok(())
}

// ── credentials（保险箱，与 hosts 无外键）─────────────────────

pub async fn credentials_list() -> Result<Vec<CredentialEntry>, EngineError> {
    let conn = crate::engine::db::db().await;
    let rows = conn
        .query_all_raw(sql(
            "SELECT id, name, kind, fingerprint, algorithm, created_at, passphrase, private_key \
             FROM credentials ORDER BY rowid ASC",
            vec![],
        ))
        .await?;
    Ok(rows
        .iter()
        .map(|r| {
            let map = row_map(r);
            let encrypted = !get(&map, "passphrase").is_empty()
                || get(&map, "private_key").contains("ENCRYPTED");
            CredentialEntry {
                id: get(&map, "id"),
                name: get(&map, "name"),
                kind: get(&map, "kind"),
                fingerprint: get(&map, "fingerprint"),
                algorithm: get(&map, "algorithm"),
                encrypted,
                created_at: get(&map, "created_at"),
            }
        })
        .collect())
}

/// 导入并校验私钥：PEM 本体 + 指纹 + 算法落库（桌面端语义：存内容不存引用）。
pub async fn credentials_import_key(
    name: &str,
    pem: &str,
    passphrase: Option<&str>,
) -> Result<ImportedKey, EngineError> {
    use russh::keys::{Error as KeyError, HashAlg, decode_secret_key};

    let passphrase = passphrase.filter(|p| !p.is_empty());
    // 先无口令解一次：区分「加密钥」与「坏钥」，encrypted 标记才诚实。
    let (key, encrypted) = match decode_secret_key(pem, None) {
        Ok(key) => (key, false),
        Err(KeyError::KeyIsEncrypted) => {
            let key = decode_secret_key(pem, passphrase).map_err(|e| match e {
                KeyError::KeyIsEncrypted => EngineError::msg("私钥已加密，需要口令"),
                _ if passphrase.is_some() => EngineError::msg("私钥口令错误"),
                _ => EngineError::msg("私钥格式无法识别"),
            })?;
            (key, true)
        }
        Err(_) => return Err(EngineError::msg("私钥格式无法识别")),
    };

    let algorithm = match key.algorithm() {
        russh::keys::Algorithm::Ed25519 => "ed25519",
        russh::keys::Algorithm::Rsa { .. } => "rsa",
        russh::keys::Algorithm::Ecdsa { .. } => "ecdsa",
        russh::keys::Algorithm::Dsa => "dsa",
        russh::keys::Algorithm::SkEd25519 => "sk-ed25519",
        russh::keys::Algorithm::SkEcdsaSha2NistP256 => "sk-ecdsa",
        _ => "unknown",
    }
    .to_string();
    let public_key = key.public_key();
    let fingerprint = public_key.fingerprint(HashAlg::Sha256).to_string();
    let public_openssh = public_key
        .to_openssh()
        .map_err(|e| EngineError::msg(format!("公钥编码失败: {e}")))?;
    let id = next_id(name, "cred");
    let now = timestamp();
    let conn = crate::engine::db::db().await;
    conn.execute_raw(sql(
        "INSERT INTO credentials \
         (id, name, kind, algorithm, public_key, private_key, passphrase, fingerprint, created_at, updated_at) \
         VALUES (?, ?, 'private_key', ?, ?, ?, ?, ?, ?, ?)",
        vec![
            id.clone().into(),
            name.into(),
            algorithm.clone().into(),
            public_openssh.into(),
            pem.into(),
            passphrase.unwrap_or("").into(),
            fingerprint.clone().into(),
            now.clone().into(),
            now.into(),
        ],
    ))
    .await?;
    Ok(ImportedKey {
        id,
        algorithm,
        fingerprint,
        encrypted,
    })
}

pub async fn credentials_get_pem(id: &str) -> Result<String, EngineError> {
    let conn = crate::engine::db::db().await;
    let row = conn
        .query_one_raw(sql(
            "SELECT private_key FROM credentials WHERE id = ? AND kind = 'private_key'",
            vec![id.into()],
        ))
        .await?;
    match row.and_then(|r| cell(&r, 0)) {
        Some(pem) if !pem.is_empty() => Ok(pem),
        _ => Err(EngineError::msg(format!("unknown credential: {id}"))),
    }
}

pub async fn credentials_rename(id: &str, name: &str) -> Result<(), EngineError> {
    let conn = crate::engine::db::db().await;
    let result = conn
        .execute_raw(sql(
            "UPDATE credentials SET name = ?, updated_at = ? WHERE id = ?",
            vec![name.into(), timestamp().into(), id.into()],
        ))
        .await?;
    if result.rows_affected() == 0 {
        return Err(EngineError::msg(format!("unknown credential: {id}")));
    }
    Ok(())
}

pub async fn credentials_remove(id: &str) -> Result<(), EngineError> {
    let conn = crate::engine::db::db().await;
    conn.execute_raw(sql("DELETE FROM credentials WHERE id = ?", vec![id.into()]))
        .await?;
    Ok(())
}

// ── trusted_hosts（TOFU，§6.4）────────────────────────────────

pub async fn trusted_hosts_list() -> Result<Vec<TrustedHostEntry>, EngineError> {
    let conn = crate::engine::db::db().await;
    let rows = conn
        .query_all_raw(sql(
            "SELECT hostname, port, key_type, fingerprint, created_at, last_seen \
             FROM trusted_hosts ORDER BY hostname ASC, port ASC",
            vec![],
        ))
        .await?;
    Ok(rows
        .iter()
        .map(|r| {
            let map = row_map(r);
            TrustedHostEntry {
                hostname: get(&map, "hostname"),
                port: get_i64(&map, "port", 22),
                key_type: get(&map, "key_type"),
                fingerprint: get(&map, "fingerprint"),
                created_at: get(&map, "created_at"),
                last_seen: get(&map, "last_seen"),
            }
        })
        .collect())
}

pub async fn trusted_hosts_remove(hostname: &str, port: i64) -> Result<(), EngineError> {
    let conn = crate::engine::db::db().await;
    conn.execute_raw(sql(
        "DELETE FROM trusted_hosts WHERE hostname = ? AND port = ?",
        vec![hostname.into(), port.into()],
    ))
    .await?;
    Ok(())
}

pub async fn trust_get(
    hostname: &str,
    port: i64,
) -> Result<Option<TrustedHostEntry>, EngineError> {
    let conn = crate::engine::db::db().await;
    let row = conn
        .query_one_raw(sql(
            "SELECT hostname, port, key_type, fingerprint, created_at, last_seen \
             FROM trusted_hosts WHERE hostname = ? AND port = ?",
            vec![hostname.into(), port.into()],
        ))
        .await?;
    Ok(row.map(|r| {
        let map = row_map(&r);
        TrustedHostEntry {
            hostname: get(&map, "hostname"),
            port: get_i64(&map, "port", 22),
            key_type: get(&map, "key_type"),
            fingerprint: get(&map, "fingerprint"),
            created_at: get(&map, "created_at"),
            last_seen: get(&map, "last_seen"),
        }
    }))
}

/// 信任落库：首次写行；密钥变更经用户显式确认后更新（created_at 保留）。
pub async fn trust_record(
    hostname: &str,
    port: i64,
    key_type: &str,
    fingerprint: &str,
) -> Result<(), EngineError> {
    let conn = crate::engine::db::db().await;
    let now = timestamp();
    conn.execute_raw(sql(
        "INSERT INTO trusted_hosts (id, hostname, port, key_type, fingerprint, created_at, last_seen) \
         VALUES (?, ?, ?, ?, ?, ?, ?) \
         ON CONFLICT(hostname, port) DO UPDATE SET \
         key_type = excluded.key_type, fingerprint = excluded.fingerprint, last_seen = excluded.last_seen",
        vec![
            next_id(hostname, "trust").into(),
            hostname.into(),
            port.into(),
            key_type.into(),
            fingerprint.into(),
            now.clone().into(),
            now.into(),
        ],
    ))
    .await?;
    Ok(())
}

/// 每次成功连接刷新 last_seen（§6.4）。
pub async fn trust_touch(hostname: &str, port: i64) -> Result<(), EngineError> {
    let conn = crate::engine::db::db().await;
    conn.execute_raw(sql(
        "UPDATE trusted_hosts SET last_seen = ? WHERE hostname = ? AND port = ?",
        vec![timestamp().into(), hostname.into(), port.into()],
    ))
    .await?;
    Ok(())
}

// ── settings（键值，未知键原样保留）───────────────────────────

pub async fn settings_get(key: &str) -> Result<Option<String>, EngineError> {
    let conn = crate::engine::db::db().await;
    let row = conn
        .query_one_raw(sql(
            "SELECT value FROM settings WHERE key = ?",
            vec![key.into()],
        ))
        .await?;
    Ok(row.and_then(|r| cell(&r, 0)))
}

pub async fn settings_set(key: &str, value: &str) -> Result<(), EngineError> {
    let conn = crate::engine::db::db().await;
    conn.execute_raw(sql(
        "INSERT INTO settings (key, value) VALUES (?, ?) \
         ON CONFLICT(key) DO UPDATE SET value = excluded.value",
        vec![key.into(), value.into()],
    ))
    .await?;
    Ok(())
}
