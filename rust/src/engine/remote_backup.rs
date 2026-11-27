//! 远程备份服务（design §6.5 P1）：WebDAV / S3 落点 + 备份 / 恢复 / 清单 /
//! 保留策略 / 回前台自动触发。
//!
//! ── 复用预案（R3）──────────────────────────────────────────────
//! `BackupStore` 为桌面端 `winssh-backup/src/lib.rs` 的逐字适配（四动作折成
//! 同一套，副本平铺在 root 下）；服务流程对齐 `winssh-service/src/backup_service.rs`
//! （perform_backup_inner / list_backups / restore_backup / delete_backup /
//! 定时调度）。落点路径、文件名口径、保留策略、状态字段与桌面端一字不差——
//! 两端经同一份 SQLite 与同一个远端目录互通。上游变更时逐字同步。

use anyhow::{Context as _, Result, anyhow, bail};

use crate::api::types::{BackupRemoteFile, EngineError};
use crate::engine::backup::{decrypt_backup, encrypt_backup};
use crate::engine::backup_config::{
    self, BackupConfig, BackupProtocol, S3Addressing, is_backup_filename,
};
use crate::engine::s3::{self, S3ConnParams};
use crate::engine::webdav::WebdavStore;
use crate::engine::backup;

/// 备份落点。WebDAV 与 S3 折成同一套四动作；副本一律平铺在 root 下。
/// 构造只装参数、不发请求。四个动作都在数据层 runtime 上 await。
pub enum BackupStore {
    Webdav(WebdavStore),
    S3 {
        bucket: Box<::s3::Bucket>,
        /// root 前缀，不带首尾 `/`；空串即桶根。
        root: String,
    },
}

impl BackupStore {
    /// 根据配置装出备份落点（桌面端 BackupStore::open 逐字同款）。
    pub fn open(config: &BackupConfig) -> Result<Self> {
        match config.protocol {
            BackupProtocol::Webdav => {
                let endpoint = config.webdav.endpoint.trim();
                if endpoint.is_empty() {
                    bail!("WebDAV 服务器地址不能为空");
                }
                let store = WebdavStore::new(
                    endpoint,
                    config.webdav.root.trim(),
                    config.webdav.username.trim(),
                    config.webdav.password.trim(),
                )?;
                Ok(Self::Webdav(store))
            }
            BackupProtocol::S3 => {
                let bucket = config.s3.bucket.trim();
                if bucket.is_empty() {
                    bail!("S3 存储桶名称 (Bucket) 不能为空");
                }
                let addressing = match config.s3.path_style {
                    true => S3Addressing::Path,
                    false => S3Addressing::VirtualHost,
                };
                let params = S3ConnParams::new(
                    &config.s3.endpoint,
                    &config.s3.access_key_id,
                    &config.s3.secret_access_key,
                    &config.s3.region,
                    addressing,
                );
                let bucket = params.bucket(bucket).context("构建 S3 存储客户端失败")?;
                Ok(Self::S3 {
                    bucket,
                    root: config.s3.root.trim().trim_matches('/').to_string(),
                })
            }
        }
    }

    /// 列出 root 下直接的那一层文件：`(文件名, 大小)`。
    pub async fn list(&self) -> Result<Vec<(String, u64)>> {
        match self {
            Self::Webdav(store) => store.list().await,
            Self::S3 { bucket, root } => {
                let prefix = s3_key(root, "");
                let pages = bucket
                    .list(prefix.clone(), Some("/".to_string()))
                    .await
                    .map_err(s3_error)?;
                Ok(pages
                    .into_iter()
                    .flat_map(|page| page.contents)
                    .filter_map(|object| {
                        let name = object.key.strip_prefix(&prefix)?;
                        (!name.is_empty()).then(|| (name.to_string(), object.size))
                    })
                    .collect())
            }
        }
    }

    /// 写一个副本（同名覆盖）。
    pub async fn write(&self, name: &str, payload: Vec<u8>) -> Result<()> {
        match self {
            Self::Webdav(store) => store.write(name, payload).await?,
            Self::S3 { bucket, root } => s3_transfer(bucket)
                .put_object(s3_key(root, name), &payload)
                .await
                .map(drop)
                .map_err(s3_error)?,
        }
        Ok(())
    }

    /// 读回一个副本的全部字节。
    pub async fn read(&self, name: &str) -> Result<Vec<u8>> {
        match self {
            Self::Webdav(store) => store.read(name).await,
            Self::S3 { bucket, root } => Ok(s3_transfer(bucket)
                .get_object(s3_key(root, name))
                .await
                .map_err(s3_error)?
                .to_vec()),
        }
    }

    /// 删一个副本。
    pub async fn delete(&self, name: &str) -> Result<()> {
        match self {
            Self::Webdav(store) => store.delete(name).await?,
            Self::S3 { bucket, root } => bucket
                .delete_object(s3_key(root, name))
                .await
                .map(drop)
                .map_err(s3_error)?,
        }
        Ok(())
    }
}

/// 副本在桶里的 key：`{root}/{name}`，root 为空就是桶根。
fn s3_key(root: &str, name: &str) -> String {
    match root.is_empty() {
        true => name.to_string(),
        false => format!("{root}/{name}"),
    }
}

/// 上传 / 下载副本用的那一只：去掉 rust-s3 默认的 60 秒整请求超时
/// （桌面端 s3_transfer 同款：几十 MB 的快照在慢上行链路上一分钟传不完）。
fn s3_transfer(bucket: &::s3::Bucket) -> ::s3::Bucket {
    let mut bucket = bucket.clone();
    bucket.set_request_timeout(None);
    bucket
}

/// rust-s3 的错误说成一行人话。
fn s3_error(error: ::s3::error::S3Error) -> anyhow::Error {
    anyhow!(s3::describe(&error))
}

// ── 服务流程（桌面端 backup_service.rs 同语义）──────────────────

/// 测试云端存储连通性：装落点 + 列一次目录。
pub async fn test_connection(config: &BackupConfig) -> Result<(), EngineError> {
    let store = BackupStore::open(config).map_err(EngineError::from)?;
    store
        .list()
        .await
        .context("连接测试失败：无法访问或列出存储目录")
        .map_err(EngineError::from)?;
    Ok(())
}

/// 执行一次完整远程备份（桌面端 perform_backup_inner 同流程）：
/// 1. 配置先落库（快照含最新配置）2. VACUUM INTO 快照 3. 加密/裸备份
/// 4. 上传 5. 按保留份数清理 6. 更新上次备份时间与状态。
pub async fn perform(config: &BackupConfig) -> Result<String, EngineError> {
    backup_config::save(config).await?;

    let store = BackupStore::open(config).map_err(EngineError::from)?;
    let raw_db = backup::snapshot_bytes().await?;
    let password = if config.encrypt && !config.password.trim().is_empty() {
        Some(config.password.trim())
    } else {
        None
    };
    let payload = encrypt_backup(&raw_db, password).map_err(EngineError::from)?;
    let filename = format!(
        "winssh_backup_{}.wspbak",
        chrono::Local::now().format("%Y%m%d_%H%M%S")
    );
    store
        .write(&filename, payload)
        .await
        .context("上传备份文件到云端存储失败")
        .map_err(EngineError::from)?;

    // 副本保留数清理：按文件名时间倒序，删除超出数量的最早备份。
    if config.retention_count > 0 {
        if let Ok(entries) = store.list().await {
            let mut backups: Vec<String> = entries
                .into_iter()
                .filter_map(|(name, _)| is_backup_filename(&name).then_some(name))
                .collect();
            backups.sort_by(|a, b| b.cmp(a));
            if backups.len() > config.retention_count as usize {
                for old in &backups[config.retention_count as usize..] {
                    if let Err(e) = store.delete(old).await {
                        log::warn!("清理旧备份文件 {old} 失败：{e:#}");
                    }
                }
            }
        }
    }

    let mut updated = config.clone();
    updated.last_backup_at = Some(crate::engine::timestamp());
    updated.last_backup_status = Some("备份成功".to_string());
    backup_config::save(&updated).await?;
    Ok(filename)
}

/// 远端备份清单（最新排最前）。updated_at 从文件名时间戳解析
/// （桌面端 list_backups 逐字同款）。
pub async fn list(config: &BackupConfig) -> Result<Vec<BackupRemoteFile>, EngineError> {
    let store = BackupStore::open(config).map_err(EngineError::from)?;
    let entries = store
        .list()
        .await
        .context("获取远端备份列表失败")
        .map_err(EngineError::from)?;
    let mut files = Vec::new();
    for (name, size) in entries {
        if is_backup_filename(&name) {
            let updated_at = name
                .strip_prefix("winssh_backup_")
                .and_then(|ts| {
                    let clean = ts.trim_end_matches(".wspbak").trim_end_matches(".db");
                    chrono::NaiveDateTime::parse_from_str(clean, "%Y%m%d_%H%M%S").ok()
                })
                .map(|dt| dt.format("%Y-%m-%d %H:%M:%S").to_string());
            files.push(BackupRemoteFile {
                name,
                size: size as i64,
                updated_at,
            });
        }
    }
    files.sort_by(|a, b| b.name.cmp(&a.name));
    Ok(files)
}

/// 从远端恢复备份：下载 → 解密 → 校验 → 整库置换（旧库保留）。
/// 只接受备份文件名口径，免得把任意路径递进来（桌面端同款防护）。
pub async fn restore(
    config: &BackupConfig,
    name: &str,
    password: Option<&str>,
) -> Result<(), EngineError> {
    if !is_backup_filename(name) {
        return Err(EngineError::msg(format!("拒绝恢复非备份文件：{name}")));
    }
    let store = BackupStore::open(config).map_err(EngineError::from)?;
    let buffer = store
        .read(name)
        .await
        .context("下载远端备份失败")
        .map_err(EngineError::from)?;
    let raw = decrypt_backup(&buffer, password).map_err(EngineError::from)?;
    backup::restore_bytes(&raw).await
}

/// 删除远端副本（只接受备份文件名口径）。
pub async fn delete(config: &BackupConfig, name: &str) -> Result<(), EngineError> {
    if !is_backup_filename(name) {
        return Err(EngineError::msg(format!("拒绝删除非备份文件：{name}")));
    }
    let store = BackupStore::open(config).map_err(EngineError::from)?;
    store
        .delete(name)
        .await
        .context("删除远端备份文件失败")
        .map_err(EngineError::from)?;
    Ok(())
}

/// 回前台 / 到期触发（design §6.5：App 不做后台常驻）。
/// 开启且距上次成功备份已满 interval_mins 才跑；失败只落状态不打断 UI
/// （桌面端定时调度同语义）。返回是否真的执行了一次备份。
pub async fn auto_check() -> Result<bool, EngineError> {
    let config = backup_config::load().await?;
    if !config.enabled || config.interval_mins == 0 {
        return Ok(false);
    }
    let should = match &config.last_backup_at {
        None => true,
        Some(last) => match chrono::NaiveDateTime::parse_from_str(last, "%Y-%m-%d %H:%M:%S") {
            Ok(last_time) => {
                let now = chrono::Local::now().naive_local();
                (now - last_time).num_minutes() >= config.interval_mins as i64
            }
            Err(_) => true,
        },
    };
    if !should {
        return Ok(false);
    }
    match perform(&config).await {
        Ok(file) => {
            log::info!("自动备份成功：{file}");
            Ok(true)
        }
        Err(e) => {
            log::error!("自动备份执行失败：{e}");
            let mut failed = config.clone();
            failed.last_backup_status = Some(format!("失败: {e}"));
            let _ = backup_config::save(&failed).await;
            Ok(false)
        }
    }
}
