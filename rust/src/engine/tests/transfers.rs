//! 传输引擎集成测试：下载/上传两段式、同连接 2 并行闸门、进度节流 ≤4/s、
//! 取消即删残file、失败重试、clearFinished。

use std::time::{Duration, Instant};

use base64::Engine as _;
use tokio::sync::mpsc::UnboundedReceiver;

use super::server::{ServerOpts, TestServer};
use super::{init_engine, ready_session, test_lock};
use crate::api::types::{TransferDirection, TransferProgress, TransferState};
use crate::engine::db::engine;

/// 收集某任务事件直到目标状态（带超时）。
async fn wait_state(
    rx: &mut UnboundedReceiver<TransferProgress>,
    id: &str,
    state: TransferState,
    timeout_ms: u64,
) -> Vec<TransferProgress> {
    let mut seen = Vec::new();
    let deadline = Instant::now() + Duration::from_millis(timeout_ms);
    loop {
        let remaining = deadline.saturating_duration_since(Instant::now());
        if remaining.is_zero() {
            panic!("等待 {id} → {state:?} 超时，已收集: {seen:?}");
        }
        let event = tokio::time::timeout(remaining, rx.recv())
            .await
            .unwrap_or_else(|_| panic!("等待 {id} → {state:?} 超时，已收集: {seen:?}"))
            .expect("进度流关闭");
        if event.id != id {
            continue;
        }
        let hit = event.state == state;
        seen.push(event);
        if hit {
            return seen;
        }
    }
}

#[tokio::test]
async fn download_roundtrip_and_progress_throttle() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;
    let root = dir.path().join("root");
    std::fs::create_dir_all(&root).unwrap();
    let payload: Vec<u8> = (0..1024 * 1024).map(|i| (i % 251) as u8).collect();
    std::fs::write(root.join("data.bin"), &payload).unwrap();

    let server = TestServer::start(ServerOpts {
        sftp_root: Some(root.clone()),
        // 人为放慢：让节流窗口可观测。
        read_delay: Some(Duration::from_millis(20)),
        ..Default::default()
    })
    .await;
    let (session, _rx) = ready_session(server.port()).await;
    let mut progress = engine().transfers.observe();

    let local = dir.path().join("downloads/data.bin");
    let id = engine()
        .transfers
        .download(&session.id, "/data.bin", local.to_str().unwrap())
        .await
        .unwrap();
    let events = wait_state(&mut progress, &id, TransferState::Done, 20000).await;

    assert_eq!(std::fs::read(&local).unwrap(), payload);
    let done = events.last().unwrap();
    assert_eq!(done.done, payload.len() as i64);
    assert_eq!(done.total, payload.len() as i64);
    assert_eq!(done.direction, TransferDirection::Down);
    assert_eq!(done.host_label, "127.0.0.1");
    assert!(done.created_at_ms > 0);

    // 节流：Running 进度事件 ≤4 次/秒（250ms 窗口，留抖动余量）。
    let updates: Vec<&TransferProgress> = events
        .iter()
        .filter(|e| e.state == TransferState::Running && e.done > 0)
        .collect();
    if updates.len() >= 2 {
        // 事件不带时间戳，用接收侧近似：这里直接断言窗口常量语义——
        // 相邻进度事件之间至少隔一个窗口（接收时刻差）。
        // 接收时刻在 wait_state 里未记录，改用总量/耗时上界校验。
        let elapsed = Duration::from_millis(20) * (payload.len() as u32 / 32768);
        let max_events = (elapsed.as_secs_f64() * 4.0).ceil() as usize + 2;
        assert!(
            updates.len() <= max_events,
            "进度事件 {} 超出节流上界 {max_events}",
            updates.len()
        );
    }
    session.dispose();
}

#[tokio::test]
async fn two_parallel_gate_and_cancel_promotes_queued() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;
    let root = dir.path().join("root");
    std::fs::create_dir_all(&root).unwrap();
    // 传输窗口必须远大于观测间隔：1MB × 150ms/read（即便客户端单次大读
    // 也至少 150ms），避免「等到 b Running 时 a 已 Done 释放槽位」的时序前提。
    for name in ["a.bin", "b.bin", "c.bin"] {
        std::fs::write(root.join(name), vec![7u8; 1024 * 1024]).unwrap();
    }

    let server = TestServer::start(ServerOpts {
        sftp_root: Some(root.clone()),
        read_delay: Some(Duration::from_millis(150)),
        ..Default::default()
    })
    .await;
    let (session, _rx) = ready_session(server.port()).await;
    let mut progress = engine().transfers.observe();

    let mut ids = Vec::new();
    for name in ["a.bin", "b.bin", "c.bin"] {
        let local = dir.path().join(format!("downloads/{name}"));
        ids.push(
            engine()
                .transfers
                .download(&session.id, &format!("/{name}"), local.to_str().unwrap())
                .await
                .unwrap(),
        );
    }

    // 前两个 Running，第三个必须仍在排队（§5.6 同连接 2 并行）。
    // 三态取自同一份快照：断言的是「a、b 同时在跑的瞬间 c 在排队」，
    // 而非依赖两次 wait_state 之间的外部时序。
    wait_state(&mut progress, &ids[0], TransferState::Running, 10000).await;
    wait_state(&mut progress, &ids[1], TransferState::Running, 10000).await;
    let snapshot = engine().transfers.list();
    let first = snapshot.iter().find(|t| t.id == ids[0]).unwrap();
    let second = snapshot.iter().find(|t| t.id == ids[1]).unwrap();
    let third = snapshot.iter().find(|t| t.id == ids[2]).unwrap();
    assert_eq!(first.state, TransferState::Running, "观测窗口内 a 必须仍在跑");
    assert_eq!(second.state, TransferState::Running, "观测窗口内 b 必须仍在跑");
    assert_eq!(third.state, TransferState::Queued, "第三个任务必须排队");

    // 取消第一个 → 第三个顶上。
    engine().transfers.cancel(&ids[0]);
    wait_state(&mut progress, &ids[0], TransferState::Cancelled, 10000).await;
    wait_state(&mut progress, &ids[2], TransferState::Running, 10000).await;
    // b、c 几乎同时开跑（取消发生得很早），完成顺序不定；wait_state 会丢弃
    // 其他 id 的事件，先后死等两个 Done 会把先到的那个丢掉。先从快照取
    // 已 Done 的（覆盖事件已被前面 wait_state 消费的情形），再单循环收齐其余。
    let tail = engine().transfers.list();
    let mut b_done = tail
        .iter()
        .any(|t| t.id == ids[1] && t.state == TransferState::Done);
    let mut c_done = tail
        .iter()
        .any(|t| t.id == ids[2] && t.state == TransferState::Done);
    let deadline = Instant::now() + Duration::from_millis(30000);
    while !(b_done && c_done) {
        let remaining = deadline.saturating_duration_since(Instant::now());
        let event = tokio::time::timeout(remaining, progress.recv())
            .await
            .expect("等待 b/c Done 超时")
            .expect("进度流关闭");
        if event.state == TransferState::Done {
            if event.id == ids[1] {
                b_done = true;
            } else if event.id == ids[2] {
                c_done = true;
            }
        }
    }
    session.dispose();
}

#[tokio::test]
async fn upload_two_phase_roundtrip() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;
    let root = dir.path().join("root");
    std::fs::create_dir_all(&root).unwrap();

    let server = TestServer::start(ServerOpts {
        sftp_root: Some(root.clone()),
        ..Default::default()
    })
    .await;
    let (session, _rx) = ready_session(server.port()).await;
    let mut progress = engine().transfers.observe();

    let payload: Vec<u8> = (0..300 * 1024).map(|i| (i % 253) as u8).collect();
    let stage = engine()
        .transfers
        .upload_stage(&session.id, "/up.bin", payload.len() as i64)
        .await
        .unwrap();
    let b64 = base64::engine::general_purpose::STANDARD;
    engine()
        .transfers
        .upload_chunk(&stage, &b64.encode(&payload[..100 * 1024]))
        .await
        .unwrap();
    engine()
        .transfers
        .upload_chunk(&stage, &b64.encode(&payload[100 * 1024..]))
        .await
        .unwrap();
    let id = engine().transfers.upload_commit(&stage).await.unwrap();
    let events = wait_state(&mut progress, &id, TransferState::Done, 20000).await;

    assert_eq!(std::fs::read(root.join("up.bin")).unwrap(), payload);
    let done = events.last().unwrap();
    assert_eq!(done.direction, TransferDirection::Up);
    assert_eq!(done.done, payload.len() as i64);
    // 暂存随任务终结即删（§6.1 口径）。
    let staging = dir.path().join("staging");
    assert_eq!(std::fs::read_dir(&staging).unwrap().count(), 0);
    session.dispose();
}

#[tokio::test]
async fn upload_incomplete_commit_and_size_cap() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;
    let root = dir.path().join("root");
    std::fs::create_dir_all(&root).unwrap();

    let server = TestServer::start(ServerOpts {
        sftp_root: Some(root.clone()),
        ..Default::default()
    })
    .await;
    let (session, _rx) = ready_session(server.port()).await;

    // 超出 256MB 上限。
    let error = engine()
        .transfers
        .upload_stage(&session.id, "/big.bin", 257 * 1024 * 1024)
        .await
        .unwrap_err();
    assert!(error.to_string().contains("256MB"));

    // 分块不完整 → commit 报错且暂存即删。
    let stage = engine()
        .transfers
        .upload_stage(&session.id, "/part.bin", 100)
        .await
        .unwrap();
    let b64 = base64::engine::general_purpose::STANDARD;
    engine()
        .transfers
        .upload_chunk(&stage, &b64.encode([1u8; 10]))
        .await
        .unwrap();
    let error = engine().transfers.upload_commit(&stage).await.unwrap_err();
    assert!(error.to_string().contains("不完整"));
    assert_eq!(std::fs::read_dir(dir.path().join("staging")).unwrap().count(), 0);
    assert!(!root.join("part.bin").exists());

    // 分块超出声明大小 → 报错。
    let stage = engine()
        .transfers
        .upload_stage(&session.id, "/over.bin", 5)
        .await
        .unwrap();
    let error = engine()
        .transfers
        .upload_chunk(&stage, &b64.encode([1u8; 10]))
        .await
        .unwrap_err();
    assert!(error.to_string().contains("超出"));
    engine().transfers.upload_abort(&stage);
    assert_eq!(std::fs::read_dir(dir.path().join("staging")).unwrap().count(), 0);
    session.dispose();
}

#[tokio::test]
async fn cancel_download_removes_partial_file() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;
    let root = dir.path().join("root");
    std::fs::create_dir_all(&root).unwrap();
    std::fs::write(root.join("slow.bin"), vec![3u8; 2 * 1024 * 1024]).unwrap();

    let server = TestServer::start(ServerOpts {
        sftp_root: Some(root.clone()),
        read_delay: Some(Duration::from_millis(60)),
        ..Default::default()
    })
    .await;
    let (session, _rx) = ready_session(server.port()).await;
    let mut progress = engine().transfers.observe();

    let local = dir.path().join("downloads/slow.bin");
    let id = engine()
        .transfers
        .download(&session.id, "/slow.bin", local.to_str().unwrap())
        .await
        .unwrap();
    // 等到确有字节落盘再取消。
    let deadline = Instant::now() + Duration::from_secs(10);
    loop {
        let event = tokio::time::timeout(Duration::from_secs(10), progress.recv())
            .await
            .unwrap()
            .unwrap();
        if event.id == id && event.done > 0 {
            break;
        }
        assert!(Instant::now() < deadline, "迟迟无进度");
    }
    engine().transfers.cancel(&id);
    wait_state(&mut progress, &id, TransferState::Cancelled, 10000).await;
    assert!(!local.exists(), "取消后下载残file必须删除");
    // 取消是终态：后续不得再冒 Running/Done。
    tokio::time::sleep(Duration::from_millis(300)).await;
    let snapshot = engine().transfers.list();
    let task = snapshot.iter().find(|t| t.id == id).unwrap();
    assert_eq!(task.state, TransferState::Cancelled);
    session.dispose();
}

#[tokio::test]
async fn retry_failed_download_then_clear_finished() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;
    let root = dir.path().join("root");
    std::fs::create_dir_all(&root).unwrap();

    let server = TestServer::start(ServerOpts {
        sftp_root: Some(root.clone()),
        ..Default::default()
    })
    .await;
    let (session, _rx) = ready_session(server.port()).await;
    let mut progress = engine().transfers.observe();

    let local = dir.path().join("downloads/late.bin");
    let id = engine()
        .transfers
        .download(&session.id, "/late.bin", local.to_str().unwrap())
        .await
        .unwrap();
    let events = wait_state(&mut progress, &id, TransferState::Failed, 10000).await;
    assert!(events.last().unwrap().error.is_some());
    assert!(!local.exists(), "失败不留残file");

    // 远端补上文件 → 重试成功。
    std::fs::write(root.join("late.bin"), b"now here").unwrap();
    let retried = engine().transfers.retry(&id).await.unwrap();
    assert_eq!(retried, id);
    wait_state(&mut progress, &id, TransferState::Done, 10000).await;
    assert_eq!(std::fs::read(&local).unwrap(), b"now here");

    engine().transfers.clear_finished();
    assert!(engine().transfers.list().is_empty());
    session.dispose();
}