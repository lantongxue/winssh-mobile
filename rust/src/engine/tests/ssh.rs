//! SSH 状态机集成测试：TOFU（未知/变更/匹配/拒绝）、密码/公钥/问答认证、
//! shell 回显与 backlog、reconnect 保 id 保 backlog、exit-status、probe。

use russh::keys::{Algorithm, PrivateKey, ssh_key::LineEnding};
use russh::{MethodKind, MethodSet};

use super::server::{ServerOpts, TestServer};
use super::{collect_until, init_engine, is_state, opts, test_lock};
use crate::api::types::{
    AuthMethodKind, HostKeyStatusKind, SessionEvent, SessionStateKind,
};
use crate::engine::session::Session;
use crate::engine::store;

#[tokio::test]
async fn password_tofu_shell_echo_backlog_disconnect() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;
    let server = TestServer::start(ServerOpts::default()).await;

    let (session, mut rx) = Session::start_with_events(opts(server.port()));
    let events = collect_until(&mut rx, 8000, |e| {
        matches!(e, SessionEvent::HostKey { .. })
    })
    .await;
    assert!(events.iter().any(|e| is_state(e, SessionStateKind::Connecting)));
    assert!(events.iter().any(|e| is_state(e, SessionStateKind::Hostkey)));
    let fingerprint = match events.last().unwrap() {
        SessionEvent::HostKey {
            status,
            fingerprint_sha256,
            key_type,
        } => {
            assert_eq!(*status, HostKeyStatusKind::Unknown);
            assert_eq!(key_type, "ssh-ed25519");
            fingerprint_sha256.clone()
        }
        _ => unreachable!(),
    };
    assert_eq!(fingerprint, server.fingerprint());

    session.respond_host_key(true).await.unwrap();
    let events = collect_until(&mut rx, 8000, |e| {
        matches!(e, SessionEvent::Auth { .. })
    })
    .await;
    assert!(events.iter().any(|e| is_state(e, SessionStateKind::Auth)));
    match events.last().unwrap() {
        SessionEvent::Auth { methods, failure } => {
            assert_eq!(methods, &[AuthMethodKind::Password]);
            assert!(failure.is_none());
        }
        _ => unreachable!(),
    }

    session.auth_password("secret".into()).await.unwrap();
    collect_until(&mut rx, 8000, |e| is_state(e, SessionStateKind::Ready)).await;

    // TOFU 信任落库（§6.4）。
    let record = store::trust_get("127.0.0.1", server.port() as i64)
        .await
        .unwrap()
        .expect("信任记录应已落库");
    assert_eq!(record.fingerprint, fingerprint);

    session.open_shell(80, 24).await.unwrap();
    collect_until(&mut rx, 8000, |e| {
        matches!(e, SessionEvent::Data { data } if data.contains("welcome"))
    })
    .await;
    session.write("hello\n");
    collect_until(&mut rx, 8000, |e| {
        matches!(e, SessionEvent::Data { data } if data.contains("hello"))
    })
    .await;
    let backlog = session.backlog();
    assert!(backlog.contains("welcome") && backlog.contains("hello"));
    assert!(session.probe().await, "ready 连接探活应为 true");

    session.disconnect();
    let events = collect_until(&mut rx, 8000, |e| {
        is_state(e, SessionStateKind::Disconnected)
    })
    .await;
    let reason = match events.last().unwrap() {
        SessionEvent::State { reason, .. } => reason.clone(),
        _ => unreachable!(),
    };
    assert_eq!(reason.as_deref(), Some("user"));
    assert!(!session.probe().await, "断开后探活应为 false");
    session.dispose();
}

#[tokio::test]
async fn hostkey_reject_does_not_record_trust() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;
    let server = TestServer::start(ServerOpts::default()).await;

    let (session, mut rx) = Session::start_with_events(opts(server.port()));
    collect_until(&mut rx, 8000, |e| {
        matches!(e, SessionEvent::HostKey { .. })
    })
    .await;
    session.respond_host_key(false).await.unwrap();
    collect_until(&mut rx, 8000, |e| {
        is_state(e, SessionStateKind::Failed) || is_state(e, SessionStateKind::Disconnected)
    })
    .await;
    assert!(
        store::trust_get("127.0.0.1", server.port() as i64)
            .await
            .unwrap()
            .is_none(),
        "拒绝后绝不落信任记录"
    );
    session.dispose();
}

#[tokio::test]
async fn hostkey_changed_emits_changed_status() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;
    let server = TestServer::start(ServerOpts::default()).await;
    store::trust_record(
        "127.0.0.1",
        server.port() as i64,
        "ssh-ed25519",
        "SHA256:stale-fingerprint",
    )
    .await
    .unwrap();

    let (session, mut rx) = Session::start_with_events(opts(server.port()));
    let events = collect_until(&mut rx, 8000, |e| {
        matches!(e, SessionEvent::HostKey { .. })
    })
    .await;
    match events.last().unwrap() {
        SessionEvent::HostKey { status, .. } => {
            assert_eq!(*status, HostKeyStatusKind::Changed);
        }
        _ => unreachable!(),
    }
    session.respond_host_key(false).await.unwrap();
    collect_until(&mut rx, 8000, |e| {
        is_state(e, SessionStateKind::Failed) || is_state(e, SessionStateKind::Disconnected)
    })
    .await;
    // 拒绝不覆盖旧记录。
    let record = store::trust_get("127.0.0.1", server.port() as i64)
        .await
        .unwrap()
        .unwrap();
    assert_eq!(record.fingerprint, "SHA256:stale-fingerprint");
    session.dispose();
}

#[tokio::test]
async fn hostkey_match_is_silent_and_touches_last_seen() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;
    let server = TestServer::start(ServerOpts::default()).await;
    store::trust_record(
        "127.0.0.1",
        server.port() as i64,
        "ssh-ed25519",
        &server.fingerprint(),
    )
    .await
    .unwrap();

    let (session, mut rx) = Session::start_with_events(opts(server.port()));
    let events = collect_until(&mut rx, 8000, |e| {
        matches!(e, SessionEvent::Auth { .. })
    })
    .await;
    assert!(
        !events.iter().any(|e| matches!(e, SessionEvent::HostKey { .. })),
        "匹配的信任不应弹 hostkey 事件"
    );
    assert!(
        !events.iter().any(|e| is_state(e, SessionStateKind::Hostkey)),
        "匹配的信任不应进入 hostkey 状态"
    );
    let record = store::trust_get("127.0.0.1", server.port() as i64)
        .await
        .unwrap()
        .unwrap();
    assert!(!record.last_seen.is_empty(), "last_seen 应被刷新");
    session.dispose();
}

#[tokio::test]
async fn publickey_auth_and_encrypted_key_failures() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;

    let key = PrivateKey::random(&mut rand::rng(), Algorithm::Ed25519).unwrap();
    let server = TestServer::start(ServerOpts {
        password: None,
        pubkey: Some(key.public_key().clone()),
        methods: MethodSet::from(&[MethodKind::PublicKey][..]),
        ..Default::default()
    })
    .await;

    let (session, mut rx) = Session::start_with_events(opts(server.port()));
    collect_until(&mut rx, 8000, |e| {
        matches!(e, SessionEvent::HostKey { .. })
    })
    .await;
    session.respond_host_key(true).await.unwrap();
    collect_until(&mut rx, 8000, |e| matches!(e, SessionEvent::Auth { .. })).await;

    // 加密私钥：无口令 / 错口令 → Auth failure 事件（不断线）。
    let encrypted = key.encrypt(&mut rand::rng(), "pass123").unwrap();
    let enc_pem = encrypted.to_openssh(LineEnding::LF).unwrap().to_string();
    session.auth_key(enc_pem.clone(), None).await.unwrap();
    let events = collect_until(&mut rx, 8000, |e| {
        matches!(e, SessionEvent::Auth { failure: Some(_), .. })
    })
    .await;
    match events.last().unwrap() {
        SessionEvent::Auth { failure, .. } => {
            assert_eq!(failure.as_deref(), Some("私钥已加密，需要口令"));
        }
        _ => unreachable!(),
    }
    session
        .auth_key(enc_pem.clone(), Some("wrong".into()))
        .await
        .unwrap();
    let events = collect_until(&mut rx, 8000, |e| {
        matches!(e, SessionEvent::Auth { failure: Some(_), .. })
    })
    .await;
    match events.last().unwrap() {
        SessionEvent::Auth { failure, .. } => {
            assert_eq!(failure.as_deref(), Some("私钥口令错误"));
        }
        _ => unreachable!(),
    }

    // 正确口令 → ready。
    session
        .auth_key(enc_pem, Some("pass123".into()))
        .await
        .unwrap();
    collect_until(&mut rx, 8000, |e| is_state(e, SessionStateKind::Ready)).await;
    session.dispose();
}

#[tokio::test]
async fn wrong_password_emits_failure_then_retry_succeeds() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;
    let server = TestServer::start(ServerOpts::default()).await;

    let (session, mut rx) = Session::start_with_events(opts(server.port()));
    collect_until(&mut rx, 8000, |e| {
        matches!(e, SessionEvent::HostKey { .. })
    })
    .await;
    session.respond_host_key(true).await.unwrap();
    collect_until(&mut rx, 8000, |e| matches!(e, SessionEvent::Auth { .. })).await;

    session.auth_password("wrong".into()).await.unwrap();
    let events = collect_until(&mut rx, 8000, |e| {
        matches!(e, SessionEvent::Auth { failure: Some(_), .. })
    })
    .await;
    match events.last().unwrap() {
        SessionEvent::Auth { failure, methods } => {
            assert_eq!(failure.as_deref(), Some("password"));
            assert_eq!(methods, &[AuthMethodKind::Password]);
        }
        _ => unreachable!(),
    }
    session.auth_password("secret".into()).await.unwrap();
    collect_until(&mut rx, 8000, |e| is_state(e, SessionStateKind::Ready)).await;
    session.dispose();
}

#[tokio::test]
async fn keyboard_interactive_auto_start_and_retry() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;
    let server = TestServer::start(ServerOpts {
        password: None,
        ki_answer: Some("123456".into()),
        methods: MethodSet::from(&[MethodKind::KeyboardInteractive][..]),
        ..Default::default()
    })
    .await;

    let (session, mut rx) = Session::start_with_events(opts(server.port()));
    collect_until(&mut rx, 8000, |e| {
        matches!(e, SessionEvent::HostKey { .. })
    })
    .await;
    session.respond_host_key(true).await.unwrap();
    // 仅 k-i：引擎自动发起问答，无 Auth 卡片事件。
    let events = collect_until(&mut rx, 8000, |e| {
        matches!(e, SessionEvent::Interactive { .. })
    })
    .await;
    assert!(
        !events.iter().any(|e| matches!(e, SessionEvent::Auth { .. })),
        "仅 k-i 时不应先发 Auth 卡片"
    );
    match events.last().unwrap() {
        SessionEvent::Interactive {
            name,
            prompts,
            ..
        } => {
            assert_eq!(name, "OTP");
            assert_eq!(prompts.len(), 1);
            assert_eq!(prompts[0].prompt, "Code: ");
            assert!(!prompts[0].echo);
        }
        _ => unreachable!(),
    }

    // 错答案 → failure 事件后自动重发问答。
    session
        .respond_interactive(vec!["000000".into()])
        .await
        .unwrap();
    let events = collect_until(&mut rx, 8000, |e| {
        matches!(e, SessionEvent::Interactive { .. })
    })
    .await;
    assert!(
        events.iter().any(|e| matches!(
            e,
            SessionEvent::Auth { failure: Some(f), .. } if f == "interactive"
        )),
        "错答案应先发 interactive failure"
    );
    session
        .respond_interactive(vec!["123456".into()])
        .await
        .unwrap();
    collect_until(&mut rx, 8000, |e| is_state(e, SessionStateKind::Ready)).await;
    session.dispose();
}

#[tokio::test]
async fn reconnect_keeps_id_and_backlog() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;
    let server = TestServer::start(ServerOpts::default()).await;

    let (session, mut rx) = Session::start_with_events(opts(server.port()));
    let id = session.id.clone();
    collect_until(&mut rx, 8000, |e| {
        matches!(e, SessionEvent::HostKey { .. })
    })
    .await;
    session.respond_host_key(true).await.unwrap();
    collect_until(&mut rx, 8000, |e| matches!(e, SessionEvent::Auth { .. })).await;
    session.auth_password("secret".into()).await.unwrap();
    collect_until(&mut rx, 8000, |e| is_state(e, SessionStateKind::Ready)).await;
    session.open_shell(80, 24).await.unwrap();
    collect_until(&mut rx, 8000, |e| {
        matches!(e, SessionEvent::Data { data } if data.contains("welcome"))
    })
    .await;

    session.reconnect().await.unwrap();
    // 重连：hostkey 已信任 → 静默直达 Auth。
    let events = collect_until(&mut rx, 8000, |e| {
        matches!(e, SessionEvent::Auth { .. })
    })
    .await;
    assert!(events.iter().any(|e| is_state(e, SessionStateKind::Connecting)));
    assert!(
        !events.iter().any(|e| matches!(e, SessionEvent::HostKey { .. })),
        "重连时已信任主机不应再弹 hostkey"
    );
    assert_eq!(session.id, id, "reconnect 沿用同一会话 id");
    assert!(
        session.backlog().contains("welcome"),
        "backlog 跨 reconnect 保留（§3.4）"
    );
    session.auth_password("secret".into()).await.unwrap();
    collect_until(&mut rx, 8000, |e| is_state(e, SessionStateKind::Ready)).await;
    session.dispose();
}

#[tokio::test]
async fn exit_status_emits_exit_then_disconnected() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;
    let server = TestServer::start(ServerOpts::default()).await;

    let (session, mut rx) = Session::start_with_events(opts(server.port()));
    collect_until(&mut rx, 8000, |e| {
        matches!(e, SessionEvent::HostKey { .. })
    })
    .await;
    session.respond_host_key(true).await.unwrap();
    collect_until(&mut rx, 8000, |e| matches!(e, SessionEvent::Auth { .. })).await;
    session.auth_password("secret".into()).await.unwrap();
    collect_until(&mut rx, 8000, |e| is_state(e, SessionStateKind::Ready)).await;
    session.open_shell(80, 24).await.unwrap();
    collect_until(&mut rx, 8000, |e| {
        matches!(e, SessionEvent::Data { data } if data.contains("welcome"))
    })
    .await;

    session.write("exit\n");
    let events = collect_until(&mut rx, 8000, |e| {
        matches!(e, SessionEvent::Exit { .. })
    })
    .await;
    match events.last().unwrap() {
        SessionEvent::Exit { code } => assert_eq!(*code, Some(0)),
        _ => unreachable!(),
    }
    let events = collect_until(&mut rx, 8000, |e| {
        is_state(e, SessionStateKind::Disconnected)
    })
    .await;
    match events.last().unwrap() {
        SessionEvent::State { reason, .. } => assert_eq!(reason.as_deref(), Some("exit")),
        _ => unreachable!(),
    }
    session.dispose();
}