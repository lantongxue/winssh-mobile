//! .wspbak 备份容器（design §6.5）：VACUUM INTO 快照 → 容器封装 → 导出；
//! 解包 → 校验 → 整库恢复（旧库加时间戳后缀保留，桌面端同语义）。
//!
//! ── 容器格式复用预案（R3）──────────────────────────────────────
//! 下方「逐字副本」段为桌面端 `winssh-pro/crates/winssh-backup/src/lib.rs`
//! （2026-11-27 核实，版本 0.1.0）中容器常量与 `encrypt_backup` /
//! `decrypt_backup` 两函数的逐字复制。整 crate 经 s3/webdav → domain →
//! gpui_kit 依赖桌面 GUI，移动端不可整包复用，故按 design §6.5 预案复制。
//! **同步规则**：上游该两函数或常量变更时，本段逐字同步，加密依赖钉与桌面
//! workspace 同版本（aes-gcm 0.11.1 / pbkdf2 0.13 / sha2 0.11 / rand 0.10，
//! 见 Cargo.toml）；不得自行改绘字节格式。上游拆出无远端依赖的
//! `winssh-backup-format` 小 crate 后，本段删除、改回 path 依赖（单一事实来源）。

use std::path::{Path, PathBuf};

use sea_orm::ConnectionTrait;

use crate::api::types::{BackupExport, BackupSummary, EngineError};
use crate::engine::db;

// ── 逐字副本 开始（源：winssh-backup/src/lib.rs，见文件头同步规则）──

use aes_gcm::aead::{Aead, KeyInit};
use aes_gcm::{Aes256Gcm, Nonce};
use anyhow::{Context as _, Result, anyhow, bail};
use pbkdf2::pbkdf2_hmac;
use rand::RngExt;
use sha2::Sha256;

/// 备份文件魔数头：用于校验与识别备份格式。
pub const BACKUP_MAGIC: &[u8; 6] = b"WSPBAK";
/// 备份格式版本。
pub const BACKUP_VERSION: u8 = 1;
/// 未加密标志（裸备份）。
pub const FLAG_RAW: u8 = 0;
/// AES-256-GCM 加密标志。
pub const FLAG_AES256_GCM: u8 = 1;

/// PBKDF2 迭代次数。
const PBKDF2_ROUNDS: u32 = 100_000;
/// 盐长度（16 字节）。
const SALT_LEN: usize = 16;
/// Nonce 长度（12 字节，96 位）。
const NONCE_LEN: usize = 12;

/// 将数据库二进制快照打包为备份数据包。
///
/// 若 `password` 存在且非空，使用 AES-256-GCM 加密；否则输出带有 Raw 标记的裸备份数据包。
pub fn encrypt_backup(raw_db: &[u8], password: Option<&str>) -> Result<Vec<u8>> {
    let password = password.map(str::trim).unwrap_or("");
    if password.is_empty() {
        // 裸备份：魔数(6) + 版本(1) + 标志0(1) + 数据
        let mut out = Vec::with_capacity(8 + raw_db.len());
        out.extend_from_slice(BACKUP_MAGIC);
        out.push(BACKUP_VERSION);
        out.push(FLAG_RAW);
        out.extend_from_slice(raw_db);
        return Ok(out);
    }

    // AES-256-GCM 加密
    let mut salt = [0u8; SALT_LEN];
    let mut nonce_bytes = [0u8; NONCE_LEN];
    let mut rng = rand::rng();
    rng.fill(&mut salt);
    rng.fill(&mut nonce_bytes);

    let mut key = [0u8; 32];
    pbkdf2_hmac::<Sha256>(password.as_bytes(), &salt, PBKDF2_ROUNDS, &mut key);

    let cipher =
        Aes256Gcm::new_from_slice(&key).map_err(|e| anyhow!("初始化 AES 加密器失败: {e}"))?;
    let nonce = Nonce::from(nonce_bytes);
    let ciphertext = cipher
        .encrypt(&nonce, raw_db)
        .map_err(|e| anyhow!("AES 加密数据失败: {e}"))?;

    let mut out = Vec::with_capacity(8 + SALT_LEN + NONCE_LEN + ciphertext.len());
    out.extend_from_slice(BACKUP_MAGIC);
    out.push(BACKUP_VERSION);
    out.push(FLAG_AES256_GCM);
    out.extend_from_slice(&salt);
    out.extend_from_slice(&nonce_bytes);
    out.extend_from_slice(&ciphertext);
    Ok(out)
}

/// 解析并解密备份数据包，还原出原始 SQLite 数据库字节流。
///
/// 兼容直接上传的原始 SQLite 库文件（魔数以 `SQLite format 3\0` 开头）。
pub fn decrypt_backup(payload: &[u8], password: Option<&str>) -> Result<Vec<u8>> {
    // 兼容未经封装的原生 SQLite 库文件
    if payload.starts_with(b"SQLite format 3\0") {
        return Ok(payload.to_vec());
    }

    if payload.len() < 8 || &payload[0..6] != BACKUP_MAGIC {
        bail!("无效的备份文件格式：缺少 WSPBAK 签名");
    }

    let version = payload[6];
    if version != BACKUP_VERSION {
        bail!("不受支持的备份版本号：{version}");
    }

    let flag = payload[7];
    match flag {
        FLAG_RAW => {
            // 裸备份，直接提取数据
            Ok(payload[8..].to_vec())
        }
        FLAG_AES256_GCM => {
            let password = password.map(str::trim).unwrap_or("");
            if password.is_empty() {
                bail!("此备份已通过 AES 加密，请输入解密密码");
            }

            let min_len = 8 + SALT_LEN + NONCE_LEN + 16; // 至少包含 16 字节 GCM tag
            if payload.len() < min_len {
                bail!("备份文件损坏：数据长度过短");
            }

            let salt = &payload[8..8 + SALT_LEN];
            let nonce_bytes: [u8; NONCE_LEN] = payload[8 + SALT_LEN..8 + SALT_LEN + NONCE_LEN]
                .try_into()
                .map_err(|_| anyhow!("Nonce 长度错误"))?;
            let ciphertext = &payload[8 + SALT_LEN + NONCE_LEN..];

            let mut key = [0u8; 32];
            pbkdf2_hmac::<Sha256>(password.as_bytes(), salt, PBKDF2_ROUNDS, &mut key);

            let cipher = Aes256Gcm::new_from_slice(&key)
                .map_err(|e| anyhow!("初始化 AES 解密器失败: {e}"))?;
            let nonce = Nonce::from(nonce_bytes);
            let plaintext = cipher
                .decrypt(&nonce, ciphertext)
                .map_err(|_| anyhow!("解密失败：密码错误或备份文件已损坏"))?;

            Ok(plaintext)
        }
        unknown => bail!("未知的加密类型代码：{unknown}"),
    }
}

// ── 逐字副本 结束 ─────────────────────────────────────────────

/// 容器头探针（导入预览第一步）：只读魔数/版本/加密标志，不解密、不落库。
/// 错误文案与 `decrypt_backup` 同口径；裸 SQLite 文件视为未加密（同款兼容）。
pub async fn probe(path: &str) -> Result<bool, EngineError> {
    use tokio::io::AsyncReadExt;
    let mut file = tokio::fs::File::open(path)
        .await
        .map_err(|e| EngineError::msg(format!("读取备份失败: {e}")))?;
    let mut header = [0u8; 16];
    file.read_exact(&mut header)
        .await
        .map_err(|_| EngineError::msg("无效的备份文件格式：文件过短"))?;
    if header.starts_with(b"SQLite format 3\0") {
        return Ok(false);
    }
    if &header[0..6] != BACKUP_MAGIC {
        return Err(EngineError::msg("无效的备份文件格式：缺少 WSPBAK 签名"));
    }
    if header[6] != BACKUP_VERSION {
        return Err(EngineError::msg(format!(
            "不受支持的备份版本号：{}",
            header[6]
        )));
    }
    match header[7] {
        FLAG_RAW => Ok(false),
        FLAG_AES256_GCM => Ok(true),
        unknown => Err(EngineError::msg(format!("未知的加密类型代码：{unknown}"))),
    }
}

/// VACUUM INTO 一致性只读快照（§6.5，与桌面端 build_snapshot 同）：
/// VACUUM INTO 不可用时兜底 wal_checkpoint(TRUNCATE) 后直读库文件。
async fn snapshot(conn: &sea_orm::DatabaseConnection, target: &Path) -> Result<(), EngineError> {
    let escaped = target.to_string_lossy().replace('\'', "''");
    match conn
        .execute_unprepared(&format!("VACUUM INTO '{escaped}'"))
        .await
    {
        Ok(_) => Ok(()),
        Err(err) => {
            log::warn!("VACUUM INTO 生成快照失败 ({err:#})，尝试直接读取数据库文件");
            let _ = tokio::fs::remove_file(target).await;
            conn.execute_unprepared("PRAGMA wal_checkpoint(TRUNCATE)")
                .await
                .with_context(|| "数据库快照失败")
                .map_err(EngineError::from)?;
            let main = db::data_dir().await.join("winssh-pro.db");
            tokio::fs::copy(&main, target)
                .await
                .map_err(|e| EngineError::msg(format!("读取数据库文件失败: {e}")))?;
            Ok(())
        }
    }
}

/// VACUUM INTO 一致性快照的原始字节（本地导出与远程备份共用）。
pub async fn snapshot_bytes() -> Result<Vec<u8>, EngineError> {
    let dir = db::data_dir().await.join("backups");
    tokio::fs::create_dir_all(&dir)
        .await
        .map_err(|e| EngineError::msg(format!("创建备份目录失败: {e}")))?;
    let conn = db::db().await;
    let snap = dir.join(format!(".snapshot_{}.db", crate::engine::now_ms()));
    snapshot(&conn, &snap).await?;
    let raw = tokio::fs::read(&snap)
        .await
        .map_err(|e| EngineError::msg(format!("读取快照失败: {e}")))?;
    let _ = tokio::fs::remove_file(&snap).await;
    Ok(raw)
}

/// 导出：快照 → 容器 → dataDir/backups/winssh_backup_YYYYMMDD_HHMMSS.wspbak。
pub async fn export(password: Option<&str>) -> Result<BackupExport, EngineError> {
    let dir = db::data_dir().await.join("backups");
    let raw = snapshot_bytes().await?;
    let payload = encrypt_backup(&raw, password).map_err(EngineError::from)?;
    let stamp = chrono::Local::now().format("%Y%m%d_%H%M%S");
    let mut path = dir.join(format!("winssh_backup_{stamp}.wspbak"));
    // 同秒多次导出：加序号，不覆盖。
    let mut n = 1;
    while path.exists() {
        path = dir.join(format!("winssh_backup_{stamp}_{n}.wspbak"));
        n += 1;
    }
    tokio::fs::write(&path, &payload)
        .await
        .map_err(|e| EngineError::msg(format!("写入备份失败: {e}")))?;
    Ok(BackupExport {
        path: path.to_string_lossy().into_owned(),
        size: payload.len() as i64,
    })
}

/// 只读打开快照副本做校验/计数（不跑迁移、不碰主库）。
async fn open_snapshot_ro(
    bytes: &[u8],
) -> Result<(sea_orm::DatabaseConnection, PathBuf), EngineError> {
    if !bytes.starts_with(b"SQLite format 3\0") {
        return Err(EngineError::msg("备份内容不是 SQLite 数据库"));
    }
    let tmp = std::env::temp_dir().join(format!(
        "winssh-inspect-{}-{}.db",
        std::process::id(),
        crate::engine::now_ms()
    ));
    tokio::fs::write(&tmp, bytes)
        .await
        .map_err(|e| EngineError::msg(format!("写临时快照失败: {e}")))?;
    let options = sea_orm::sqlx::sqlite::SqliteConnectOptions::new()
        .filename(&tmp)
        .read_only(true)
        .create_if_missing(false);
    let pool = sea_orm::sqlx::sqlite::SqlitePoolOptions::new()
        .max_connections(1)
        .connect_with(options)
        .await
        .map_err(|e| EngineError::msg(format!("打开备份快照失败: {e}")))?;
    Ok((
        sea_orm::SqlxSqliteConnector::from_sqlx_sqlite_pool(pool),
        tmp,
    ))
}

/// 必备表校验：缺表 = 不是 WinSSH 库，拒绝。多出的表/列（桌面端 schema 更新）
/// 原样保留 —— 恢复是整库置换 + 幂等增量迁移，对更新的数据无破坏性写入（§6.5）。
async fn require_winssh_tables(conn: &sea_orm::DatabaseConnection) -> Result<(), EngineError> {
    let rows = conn
        .query_all_raw(sea_orm::Statement::from_string(
            sea_orm::DatabaseBackend::Sqlite,
            "SELECT name FROM sqlite_master WHERE type = 'table'",
        ))
        .await?;
    let names: Vec<String> = rows
        .iter()
        .filter_map(|r| r.try_get_by_index::<String>(0).ok())
        .collect();
    for required in ["host_groups", "hosts", "credentials", "trusted_hosts", "settings"] {
        if !names.iter().any(|n| n == required) {
            return Err(EngineError::msg(format!(
                "备份缺少数据表 {required}，不是 WinSSH 数据库备份"
            )));
        }
    }
    Ok(())
}

async fn count(conn: &sea_orm::DatabaseConnection, table: &str) -> Result<i64, EngineError> {
    let row = conn
        .query_one_raw(sea_orm::Statement::from_string(
            sea_orm::DatabaseBackend::Sqlite,
            format!("SELECT COUNT(*) FROM {table}"),
        ))
        .await?;
    Ok(row
        .and_then(|r| r.try_get_by_index::<i64>(0).ok())
        .unwrap_or(0))
}

/// 预览摘要：校验魔数/版本/解密 → 计数，不落库。
pub async fn inspect(
    path: &str,
    password: Option<&str>,
) -> Result<BackupSummary, EngineError> {
    let payload = tokio::fs::read(path)
        .await
        .map_err(|e| EngineError::msg(format!("读取备份失败: {e}")))?;
    let encrypted = payload.len() >= 8 && payload[7] == FLAG_AES256_GCM;
    let raw = decrypt_backup(&payload, password).map_err(EngineError::from)?;
    let (conn, tmp) = open_snapshot_ro(&raw).await?;
    let result = async {
        require_winssh_tables(&conn).await?;
        Ok(BackupSummary {
            hosts: count(&conn, "hosts").await?,
            credentials: count(&conn, "credentials").await?,
            trusted_hosts: count(&conn, "trusted_hosts").await?,
            encrypted,
        })
    }
    .await;
    let _ = conn.close().await;
    let _ = tokio::fs::remove_file(&tmp).await;
    result
}

/// 从原始 SQLite 字节整库恢复（先校验再动主库；本地导入与远程恢复共用）。
/// 旧库加时间戳后缀保留（桌面端同语义），写锁内置换连接。
pub async fn restore_bytes(raw: &[u8]) -> Result<(), EngineError> {
    let (conn, tmp) = open_snapshot_ro(raw).await?;
    let check = require_winssh_tables(&conn).await;
    let _ = conn.close().await;
    let _ = tokio::fs::remove_file(&tmp).await;
    check?;
    db::restore_db_file(raw).await
}

/// 整库恢复：读文件 → 解包 → 校验 → 置换。
pub async fn restore(path: &str, password: Option<&str>) -> Result<(), EngineError> {
    let payload = tokio::fs::read(path)
        .await
        .map_err(|e| EngineError::msg(format!("读取备份失败: {e}")))?;
    let raw = decrypt_backup(&payload, password).map_err(EngineError::from)?;
    restore_bytes(&raw).await
}
