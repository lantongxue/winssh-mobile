//! 数据层导出面：hosts / credentials / trusted_hosts / settings（§3.5）。

use crate::api::types::{
    CredentialEntry, EngineError, HostGroup, HostRow, ImportedKey, TrustedHostEntry,
};
use crate::engine::{db, store};

#[flutter_rust_bridge::frb]
pub async fn hosts_list() -> Result<Vec<HostRow>, EngineError> {
    db::run(store::hosts_list()).await
}

#[flutter_rust_bridge::frb]
pub async fn hosts_create(draft: HostRow) -> Result<HostRow, EngineError> {
    db::run(async move { store::hosts_create(draft).await }).await
}

#[flutter_rust_bridge::frb]
pub async fn hosts_update(row: HostRow) -> Result<(), EngineError> {
    db::run(async move { store::hosts_update(row).await }).await
}

#[flutter_rust_bridge::frb]
pub async fn hosts_remove(id: String) -> Result<(), EngineError> {
    db::run(async move { store::hosts_remove(&id).await }).await
}

#[flutter_rust_bridge::frb]
pub async fn host_groups() -> Result<Vec<HostGroup>, EngineError> {
    db::run(store::host_groups()).await
}

#[flutter_rust_bridge::frb]
pub async fn credentials_list() -> Result<Vec<CredentialEntry>, EngineError> {
    db::run(store::credentials_list()).await
}

#[flutter_rust_bridge::frb]
pub async fn credentials_import_key(
    name: String,
    pem: String,
    passphrase: Option<String>,
) -> Result<ImportedKey, EngineError> {
    db::run(async move { store::credentials_import_key(&name, &pem, passphrase.as_deref()).await })
        .await
}

#[flutter_rust_bridge::frb]
pub async fn credentials_get_pem(id: String) -> Result<String, EngineError> {
    db::run(async move { store::credentials_get_pem(&id).await }).await
}

#[flutter_rust_bridge::frb]
pub async fn credentials_rename(id: String, name: String) -> Result<(), EngineError> {
    db::run(async move { store::credentials_rename(&id, &name).await }).await
}

#[flutter_rust_bridge::frb]
pub async fn credentials_remove(id: String) -> Result<(), EngineError> {
    db::run(async move { store::credentials_remove(&id).await }).await
}

#[flutter_rust_bridge::frb]
pub async fn trusted_hosts_list() -> Result<Vec<TrustedHostEntry>, EngineError> {
    db::run(store::trusted_hosts_list()).await
}

#[flutter_rust_bridge::frb]
pub async fn trusted_hosts_remove(hostname: String, port: i64) -> Result<(), EngineError> {
    db::run(async move { store::trusted_hosts_remove(&hostname, port).await }).await
}

#[flutter_rust_bridge::frb]
pub async fn settings_get(key: String) -> Result<Option<String>, EngineError> {
    db::run(async move { store::settings_get(&key).await }).await
}

#[flutter_rust_bridge::frb]
pub async fn settings_set(key: String, value: String) -> Result<(), EngineError> {
    db::run(async move { store::settings_set(&key, &value).await }).await
}
