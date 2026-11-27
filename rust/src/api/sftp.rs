//! SFTP 导出面（§3.5）：同一 SSH 连接上的独立 channel。

use std::sync::Arc;

use russh_sftp::client::SftpSession;

use crate::api::types::{EngineError, RemoteEntry};
use crate::engine::db::run;
use crate::engine::sftp;

#[flutter_rust_bridge::frb(opaque)]
pub struct SftpHandle {
    inner: Arc<SftpSession>,
}

#[flutter_rust_bridge::frb]
pub async fn sftp_open(session_id: String) -> Result<SftpHandle, EngineError> {
    run(async move {
        let inner = sftp::open(&session_id).await?;
        Ok(SftpHandle { inner })
    })
    .await
}

impl SftpHandle {
    pub async fn real_path(&self, path: String) -> Result<String, EngineError> {
        let inner = self.inner.clone();
        run(async move { sftp::real_path(&inner, &path).await }).await
    }

    pub async fn list(&self, path: String) -> Result<Vec<RemoteEntry>, EngineError> {
        let inner = self.inner.clone();
        run(async move { sftp::list(&inner, &path).await }).await
    }

    pub async fn stat(&self, path: String) -> Result<RemoteEntry, EngineError> {
        let inner = self.inner.clone();
        run(async move { sftp::stat(&inner, &path).await }).await
    }

    pub async fn mkdir(&self, path: String) -> Result<(), EngineError> {
        let inner = self.inner.clone();
        run(async move { sftp::mkdir(&inner, &path).await }).await
    }

    pub async fn rename(&self, from: String, to: String) -> Result<(), EngineError> {
        let inner = self.inner.clone();
        run(async move { sftp::rename(&inner, &from, &to).await }).await
    }

    pub async fn remove(&self, path: String) -> Result<(), EngineError> {
        let inner = self.inner.clone();
        run(async move { sftp::remove(&inner, &path).await }).await
    }

    pub async fn remove_dir(&self, path: String, recursive: bool) -> Result<(), EngineError> {
        let inner = self.inner.clone();
        run(async move { sftp::remove_dir(&inner, &path, recursive).await }).await
    }

    /// 同步关闭：派到引擎 runtime 收尾，Dart 侧不阻塞。
    #[flutter_rust_bridge::frb(sync)]
    pub fn close(&self) {
        let inner = self.inner.clone();
        winssh_db::runtime().spawn(async move {
            let _ = inner.close().await;
        });
    }
}
