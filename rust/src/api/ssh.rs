//! SSH 会话导出面（§3.5）：connect 返回不透明句柄，事件单流保序，
//! Dart 包装层解复用回六条 Stream。

use std::sync::Arc;

use crate::frb_generated::StreamSink;

use crate::api::types::{ConnectOptions, EngineError, SessionEvent};
use crate::engine::db::{engine, run};
use crate::engine::session::Session;

/// 会话句柄（frb opaque）：内部 Arc 共享，Dart 侧 dispose 后释放。
#[flutter_rust_bridge::frb(opaque)]
pub struct SessionHandle {
    inner: Arc<Session>,
}

#[flutter_rust_bridge::frb]
pub async fn ssh_connect(options: ConnectOptions) -> Result<SessionHandle, EngineError> {
    run(async move {
        if !crate::engine::db::initialized() {
            return Err(EngineError::msg("引擎未初始化"));
        }
        let session = Session::start(options);
        engine()
            .sessions
            .lock()
            .unwrap()
            .insert(session.id.clone(), session.clone());
        Ok(SessionHandle { inner: session })
    })
    .await
}

impl SessionHandle {
    #[flutter_rust_bridge::frb(sync)]
    pub fn id(&self) -> String {
        self.inner.id.clone()
    }

    /// 事件单流：state/hostkey/auth/interactive/data/exit 保序。
    #[flutter_rust_bridge::frb(sync)]
    pub fn events(&self, sink: StreamSink<SessionEvent>) {
        self.inner.attach_sink(sink);
    }

    pub async fn respond_host_key(&self, trust: bool) -> Result<(), EngineError> {
        self.inner.respond_host_key(trust).await
    }

    pub async fn auth_password(&self, password: String) -> Result<(), EngineError> {
        self.inner.auth_password(password).await
    }

    pub async fn auth_key(
        &self,
        private_key_pem: String,
        passphrase: Option<String>,
    ) -> Result<(), EngineError> {
        self.inner.auth_key(private_key_pem, passphrase).await
    }

    pub async fn respond_interactive(&self, answers: Vec<String>) -> Result<(), EngineError> {
        self.inner.respond_interactive(answers).await
    }

    pub async fn open_shell(&self, cols: u32, rows: u32) -> Result<(), EngineError> {
        self.inner.open_shell(cols, rows).await
    }

    #[flutter_rust_bridge::frb(sync)]
    pub fn write(&self, data: String) {
        self.inner.write(&data);
    }

    #[flutter_rust_bridge::frb(sync)]
    pub fn resize(&self, cols: u32, rows: u32) {
        self.inner.resize(cols, rows);
    }

    pub async fn reconnect(&self) -> Result<(), EngineError> {
        self.inner.reconnect().await
    }

    #[flutter_rust_bridge::frb(sync)]
    pub fn disconnect(&self) {
        self.inner.disconnect();
    }

    pub async fn probe(&self) -> bool {
        self.inner.probe().await
    }

    pub async fn backlog(&self) -> String {
        self.inner.backlog()
    }

    #[flutter_rust_bridge::frb(sync)]
    pub fn dispose(&self) {
        self.inner.dispose();
        if crate::engine::db::initialized() {
            engine().sessions.lock().unwrap().remove(&self.inner.id);
        }
    }
}
