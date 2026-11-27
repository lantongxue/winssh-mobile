//! SFTP 集成测试：浏览排序/链接目标、增删改、递归删除不跟随链接、errno 口径。

use std::os::unix::fs::PermissionsExt;

use super::server::{ServerOpts, TestServer};
use super::{init_engine, ready_session, test_lock};
use crate::api::types::{EngineError, RemoteEntryKind};
use crate::engine::sftp;

fn sftp_code(error: &EngineError) -> &str {
    match error {
        EngineError::Sftp { code } => code,
        other => panic!("期望 Sftp 错误，实际: {other:?}"),
    }
}

#[tokio::test]
async fn browse_sort_link_target_and_ops() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;
    let root = dir.path().join("root");
    std::fs::create_dir_all(root.join("docs")).unwrap();
    std::fs::write(root.join("b.txt"), b"12345").unwrap();
    std::fs::write(root.join("A.txt"), b"abc").unwrap();
    std::os::unix::fs::symlink("docs", root.join("link")).unwrap();

    let server = TestServer::start(ServerOpts {
        sftp_root: Some(root.clone()),
        ..Default::default()
    })
    .await;
    let (session, _rx) = ready_session(server.port()).await;
    let channel = sftp::open(&session.id).await.unwrap();

    let real = sftp::real_path(&channel, ".").await.unwrap();
    assert_eq!(
        std::fs::canonicalize(&real).unwrap(),
        std::fs::canonicalize(&root).unwrap()
    );

    // 目录优先、名字不区分大小写（mock 口径）。
    let entries = sftp::list(&channel, &real).await.unwrap();
    let names: Vec<&str> = entries.iter().map(|e| e.name.as_str()).collect();
    assert_eq!(names, ["docs", "A.txt", "b.txt", "link"]);
    assert_eq!(entries[0].kind, RemoteEntryKind::Dir);
    assert_eq!(entries[3].kind, RemoteEntryKind::Link);
    assert_eq!(entries[3].link_target.as_deref(), Some("docs"));
    assert_eq!(entries[2].size, 5);

    let stat = sftp::stat(&channel, &format!("{real}/b.txt")).await.unwrap();
    assert_eq!(stat.kind, RemoteEntryKind::File);
    assert_eq!(stat.size, 5);
    assert!(stat.mode & 0o777 != 0, "mode 应带权限位");

    sftp::mkdir(&channel, &format!("{real}/new")).await.unwrap();
    assert!(root.join("new").is_dir());
    sftp::rename(
        &channel,
        &format!("{real}/A.txt"),
        &format!("{real}/C.txt"),
    )
    .await
    .unwrap();
    assert!(root.join("C.txt").exists() && !root.join("A.txt").exists());
    sftp::remove(&channel, &format!("{real}/C.txt")).await.unwrap();
    assert!(!root.join("C.txt").exists());
    sftp::remove_dir(&channel, &format!("{real}/docs"), false)
        .await
        .unwrap();
    assert!(!root.join("docs").exists());

    session.dispose();
}

#[tokio::test]
async fn recursive_remove_does_not_follow_symlinks() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;
    let root = dir.path().join("root");
    std::fs::create_dir_all(root.join("x/inner")).unwrap();
    std::fs::write(root.join("x/inner/file"), b"data").unwrap();
    std::fs::create_dir_all(root.join("outside")).unwrap();
    std::fs::write(root.join("outside/keep"), b"keep").unwrap();
    // x 里的链接指向 x 外：递归删 x 绝不跟随。
    std::os::unix::fs::symlink("../outside", root.join("x/ln")).unwrap();

    let server = TestServer::start(ServerOpts {
        sftp_root: Some(root.clone()),
        ..Default::default()
    })
    .await;
    let (session, _rx) = ready_session(server.port()).await;
    let channel = sftp::open(&session.id).await.unwrap();
    let real = sftp::real_path(&channel, ".").await.unwrap();

    sftp::remove_dir(&channel, &format!("{real}/x"), true)
        .await
        .unwrap();
    assert!(!root.join("x").exists());
    assert!(
        root.join("outside/keep").exists(),
        "链接目标（目录外）必须幸存"
    );
    session.dispose();
}

#[tokio::test]
async fn error_codes_enoent_and_eacces() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;
    let root = dir.path().join("root");
    std::fs::create_dir_all(root.join("locked")).unwrap();
    std::fs::set_permissions(root.join("locked"), std::fs::Permissions::from_mode(0o000))
        .unwrap();

    let server = TestServer::start(ServerOpts {
        sftp_root: Some(root.clone()),
        ..Default::default()
    })
    .await;
    let (session, _rx) = ready_session(server.port()).await;
    let channel = sftp::open(&session.id).await.unwrap();
    let real = sftp::real_path(&channel, ".").await.unwrap();

    let error = sftp::list(&channel, &format!("{real}/nope")).await.unwrap_err();
    assert_eq!(sftp_code(&error), "ENOENT");
    let error = sftp::stat(&channel, &format!("{real}/nope")).await.unwrap_err();
    assert_eq!(sftp_code(&error), "ENOENT");
    let error = sftp::remove(&channel, &format!("{real}/nope")).await.unwrap_err();
    assert_eq!(sftp_code(&error), "ENOENT");

    // 非 root 运行时校验 EACCES（root 无视权限位，跳过）。
    if std::fs::read_dir(root.join("locked")).is_err() {
        let error = sftp::list(&channel, &format!("{real}/locked"))
            .await
            .unwrap_err();
        assert_eq!(sftp_code(&error), "EACCES");
    }
    session.dispose();
}