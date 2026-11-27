//! 引擎宿主测试：进程内 russh 测试服务器 + 真实协议状态机。
//! 引擎是进程级单例——所有触碰引擎的测试经 TEST_LOCK 串行。

mod fake_webdav;
mod remote_backup;
mod server;
mod sftp;
mod ssh;
mod store;
mod transfers;

use std::path::Path;
use std::sync::{Arc, OnceLock};
use std::time::Duration;

use tokio::sync::{Mutex, mpsc};

use crate::api::types::{ConnectOptions, SessionEvent, SessionStateKind};
use crate::engine::session::Session;

pub fn test_lock() -> &'static Mutex<()> {
    static LOCK: OnceLock<Mutex<()>> = OnceLock::new();
    LOCK.get_or_init(|| Mutex::new(()))
}

pub async fn init_engine(dir: &Path) {
    crate::engine::db::init(dir).await.expect("引擎初始化失败");
}

pub fn opts(port: u16) -> ConnectOptions {
    ConnectOptions {
        host: "127.0.0.1".into(),
        port: port as i64,
        username: "tester".into(),
        keepalive_secs: 30,
        connect_timeout_ms: 5000,
    }
}

pub fn is_state(event: &SessionEvent, kind: SessionStateKind) -> bool {
    matches!(event, SessionEvent::State { state, .. } if *state == kind)
}

/// 读事件直到谓词命中（带超时）；返回沿途收集的全部事件。
pub async fn collect_until(
    rx: &mut mpsc::Receiver<SessionEvent>,
    timeout_ms: u64,
    pred: impl Fn(&SessionEvent) -> bool,
) -> Vec<SessionEvent> {
    let mut seen = Vec::new();
    let deadline = tokio::time::Instant::now() + Duration::from_millis(timeout_ms);
    loop {
        let remaining = deadline.saturating_duration_since(tokio::time::Instant::now());
        if remaining.is_zero() {
            panic!("事件等待超时，已收集: {seen:?}");
        }
        let event = tokio::time::timeout(remaining, rx.recv())
            .await
            .unwrap_or_else(|_| panic!("事件等待超时，已收集: {seen:?}"))
            .expect("事件流已关闭");
        let hit = pred(&event);
        seen.push(event);
        if hit {
            return seen;
        }
    }
}

/// 起到 ready 的会话（密码认证 + TOFU 信任），SFTP/传输测试共用。
pub async fn ready_session(
    port: u16,
) -> (Arc<Session>, mpsc::Receiver<SessionEvent>) {
    let (session, mut rx) = Session::start_with_events(opts(port));
    collect_until(&mut rx, 8000, |e| {
        matches!(e, SessionEvent::HostKey { .. })
    })
    .await;
    session.respond_host_key(true).await.unwrap();
    collect_until(&mut rx, 8000, |e| matches!(e, SessionEvent::Auth { .. })).await;
    session.auth_password("secret".into()).await.unwrap();
    collect_until(&mut rx, 8000, |e| is_state(e, SessionStateKind::Ready)).await;
    // SFTP/传输经引擎会话表找连接（api 层 ssh_connect 同款注册）。
    crate::engine::db::engine()
        .sessions
        .lock()
        .unwrap()
        .insert(session.id.clone(), session.clone());
    (session, rx)
}