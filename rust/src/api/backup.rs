//! 备份导出面（§3.5 / §6.5）：.wspbak 容器，与桌面端字节级一致；
//! 远程备份同步（§6.5 P1）：WebDAV / S3，与桌面端同配置同 wire 语义。

use crate::api::types::{
    BackupExport, BackupRemoteFile, BackupSummary, EngineError, S3PresetInfo,
};
use crate::engine::backup_config::{self, BackupConfig};
use crate::engine::{backup, remote_backup};
use crate::engine::db::run;

#[flutter_rust_bridge::frb]
pub async fn backup_export(password: Option<String>) -> Result<BackupExport, EngineError> {
    run(async move { backup::export(password.as_deref()).await }).await
}

/// 导入预览第一步：只读容器头判断是否加密（不解密、不碰主库）。
#[flutter_rust_bridge::frb]
pub async fn backup_is_encrypted(path: String) -> Result<bool, EngineError> {
    run(async move { backup::probe(&path).await }).await
}

#[flutter_rust_bridge::frb]
pub async fn backup_inspect(
    path: String,
    password: Option<String>,
) -> Result<BackupSummary, EngineError> {
    run(async move { backup::inspect(&path, password.as_deref()).await }).await
}

#[flutter_rust_bridge::frb]
pub async fn backup_restore(path: String, password: Option<String>) -> Result<(), EngineError> {
    run(async move { backup::restore(&path, password.as_deref()).await }).await
}

// ── 远程备份同步（§6.5 P1：WebDAV / S3）─────────────────────────

/// 读备份同步配置（settings 键 backup.config，与桌面端同 JSON）。
#[flutter_rust_bridge::frb]
pub async fn backup_config_get() -> Result<BackupConfig, EngineError> {
    run(async move { backup_config::load().await }).await
}

/// 写备份同步配置。
#[flutter_rust_bridge::frb]
pub async fn backup_config_set(config: BackupConfig) -> Result<(), EngineError> {
    run(async move { backup_config::save(&config).await }).await
}

/// S3 服务商预设五档（UI 下拉）。
#[flutter_rust_bridge::frb]
pub fn backup_s3_presets() -> Vec<S3PresetInfo> {
    backup_config::S3_PRESETS
        .iter()
        .map(|p| S3PresetInfo {
            id: p.id.to_string(),
            name: p.name.to_string(),
            default_endpoint: p.default_endpoint.to_string(),
            default_region: p.default_region.to_string(),
            path_style: p.path_style,
        })
        .collect()
}

/// 测试云端存储连通性。
#[flutter_rust_bridge::frb]
pub async fn backup_remote_test(config: BackupConfig) -> Result<(), EngineError> {
    run(async move { remote_backup::test_connection(&config).await }).await
}

/// 立即执行一次远程备份，返回副本文件名。
#[flutter_rust_bridge::frb]
pub async fn backup_remote_now(config: BackupConfig) -> Result<String, EngineError> {
    run(async move { remote_backup::perform(&config).await }).await
}

/// 远端备份清单（最新排最前）。
#[flutter_rust_bridge::frb]
pub async fn backup_remote_list(config: BackupConfig) -> Result<Vec<BackupRemoteFile>, EngineError> {
    run(async move { remote_backup::list(&config).await }).await
}

/// 从远端副本整库恢复（旧库保留）。
#[flutter_rust_bridge::frb]
pub async fn backup_remote_restore(
    config: BackupConfig,
    name: String,
    password: Option<String>,
) -> Result<(), EngineError> {
    run(async move { remote_backup::restore(&config, &name, password.as_deref()).await }).await
}

/// 删除远端副本。
#[flutter_rust_bridge::frb]
pub async fn backup_remote_delete(config: BackupConfig, name: String) -> Result<(), EngineError> {
    run(async move { remote_backup::delete(&config, &name).await }).await
}

/// 回前台 / 到期触发自动备份（App 不做后台常驻）。返回是否执行了备份。
#[flutter_rust_bridge::frb]
pub async fn backup_auto_check() -> Result<bool, EngineError> {
    run(async move { remote_backup::auto_check().await }).await
}
