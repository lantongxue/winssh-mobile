//! 备份导出面（§3.5 / §6.5）：.wspbak 容器，与桌面端字节级一致。

use crate::api::types::{BackupExport, BackupSummary, EngineError};
use crate::engine::backup;
use crate::engine::db::run;

#[flutter_rust_bridge::frb]
pub async fn backup_export(password: Option<String>) -> Result<BackupExport, EngineError> {
    run(async move { backup::export(password.as_deref()).await }).await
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
