//! 存储/备份兼容测试（§6）：未知表/列/BLOB/设置键原样保留、凭据保险箱、
//! .wspbak 与上游 winssh-backup 双向字节互证、整库恢复。

use std::collections::HashMap;

use russh::keys::{Algorithm, PrivateKey, ssh_key::LineEnding};
use sea_orm::ConnectionTrait;

use super::{init_engine, test_lock};
use crate::api::types::HostRow;
use crate::engine::{backup, store};

fn draft(name: &str) -> HostRow {
    HostRow {
        id: String::new(),
        group_id: 1,
        name: name.into(),
        user: "u".into(),
        hostname: "h.example".into(),
        port: 22,
        platform: String::new(),
        kind: "ssh".into(),
        auth_method: "password".into(),
        password: "pw".into(),
        key_content: String::new(),
        key_passphrase: String::new(),
        tags: vec!["tag1".into()],
        sort_order: 0,
        favorites: String::new(),
        passthrough: HashMap::from([("forwards".into(), "[]".into())]),
    }
}

async fn raw_exec(sql: &str) {
    let conn = crate::engine::db::db().await;
    conn.execute_raw(sea_orm::Statement::from_string(
        sea_orm::DatabaseBackend::Sqlite,
        sql,
    ))
    .await
    .unwrap();
}

async fn raw_string(sql: &str) -> Option<String> {
    let conn = crate::engine::db::db().await;
    let rows = conn
        .query_all_raw(sea_orm::Statement::from_string(
            sea_orm::DatabaseBackend::Sqlite,
            sql,
        ))
        .await
        .unwrap();
    rows.first()
        .and_then(|r| r.try_get_by_index::<String>(0).ok())
}

#[tokio::test]
async fn unknown_table_column_blob_and_settings_preserved() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;

    let created = store::hosts_create(draft("alpha")).await.unwrap();
    assert!(created.id.starts_with("alpha-"), "桌面端 id 规则");

    // 桌面端未来版本可能写入的未知表/列/BLOB/设置键。
    raw_exec("ALTER TABLE hosts ADD COLUMN future_col TEXT").await;
    raw_exec("ALTER TABLE hosts ADD COLUMN blob_col BLOB").await;
    raw_exec(&format!(
        "UPDATE hosts SET future_col = 'keepme', blob_col = X'0102' WHERE id = '{}'",
        created.id
    ))
    .await;
    raw_exec("CREATE TABLE future_table (note TEXT)").await;
    raw_exec("INSERT INTO future_table VALUES ('future')").await;
    store::settings_set("future.key", "v").await.unwrap();

    // App 侧更新：只 SET 已知列 + 合法 passthrough，其余绝不触碰。
    let mut updated = created.clone();
    updated.name = "beta".into();
    store::hosts_update(updated).await.unwrap();

    assert_eq!(
        raw_string(&format!(
            "SELECT future_col FROM hosts WHERE id = '{}'",
            created.id
        ))
        .await
        .as_deref(),
        Some("keepme"),
        "未知 TEXT 列必须原样保留"
    );
    assert_eq!(
        raw_string(&format!(
            "SELECT hex(blob_col) FROM hosts WHERE id = '{}'",
            created.id
        ))
        .await
        .as_deref(),
        Some("0102"),
        "BLOB 列不进 passthrough、写回不碰"
    );
    assert_eq!(
        raw_string("SELECT note FROM future_table").await.as_deref(),
        Some("future"),
        "未知表必须原样保留"
    );
    assert_eq!(
        store::settings_get("future.key").await.unwrap().as_deref(),
        Some("v"),
        "未知设置键必须原样保留"
    );

    // 未知 TEXT 列经 passthrough 透出（可读即可往返）。
    let rows = store::hosts_list().await.unwrap();
    let row = rows.iter().find(|r| r.id == created.id).unwrap();
    assert_eq!(row.name, "beta");
    assert_eq!(
        row.passthrough.get("future_col").map(String::as_str),
        Some("keepme")
    );
    assert_eq!(
        row.passthrough.get("forwards").map(String::as_str),
        Some("[]")
    );
    assert!(!row.passthrough.contains_key("blob_col"));

    // 默认分组只在空表时补。
    let groups = store::host_groups().await.unwrap();
    assert!(groups.iter().any(|g| g.id == 1 && g.name == "Default"));
}

#[tokio::test]
async fn credentials_key_lifecycle() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;

    let key = PrivateKey::random(&mut rand::rng(), Algorithm::Ed25519).unwrap();
    let pem = key.to_openssh(LineEnding::LF).unwrap().to_string();
    let imported = store::credentials_import_key("mykey", &pem, None)
        .await
        .unwrap();
    assert_eq!(imported.algorithm, "ed25519");
    assert!(imported.fingerprint.starts_with("SHA256:"));
    assert!(!imported.encrypted);
    assert_eq!(store::credentials_get_pem(&imported.id).await.unwrap(), pem);

    store::credentials_rename(&imported.id, "renamed").await.unwrap();
    let list = store::credentials_list().await.unwrap();
    assert_eq!(list.len(), 1);
    assert_eq!(list[0].name, "renamed");
    assert_eq!(list[0].kind, "private_key");

    // 加密钥：无口令诚实报错；带口令导入 encrypted=true。
    let encrypted = key.encrypt(&mut rand::rng(), "pw").unwrap();
    let enc_pem = encrypted.to_openssh(LineEnding::LF).unwrap().to_string();
    let error = store::credentials_import_key("enc", &enc_pem, None)
        .await
        .unwrap_err();
    assert!(error.to_string().contains("加密"));
    let imported2 = store::credentials_import_key("enc", &enc_pem, Some("pw"))
        .await
        .unwrap();
    assert!(imported2.encrypted);
    assert_eq!(
        store::credentials_get_pem(&imported2.id).await.unwrap(),
        enc_pem
    );

    // 坏钥拒绝。
    assert!(
        store::credentials_import_key("bad", "not a key", None)
            .await
            .is_err()
    );

    store::credentials_remove(&imported.id).await.unwrap();
    store::credentials_remove(&imported2.id).await.unwrap();
    assert!(store::credentials_list().await.unwrap().is_empty());
}

#[tokio::test]
async fn settings_roundtrip_and_schema_tables() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;

    assert!(store::settings_get("app.theme").await.unwrap().is_none());
    store::settings_set("app.theme", "dark").await.unwrap();
    assert_eq!(
        store::settings_get("app.theme").await.unwrap().as_deref(),
        Some("dark")
    );
    store::settings_set("app.theme", "light").await.unwrap();
    assert_eq!(
        store::settings_get("app.theme").await.unwrap().as_deref(),
        Some("light")
    );

    // 与桌面端同一份 SCHEMA（winssh-db connect）：核心表齐全。
    let conn = crate::engine::db::db().await;
    let rows = conn
        .query_all_raw(sea_orm::Statement::from_string(
            sea_orm::DatabaseBackend::Sqlite,
            "SELECT name FROM sqlite_master WHERE type = 'table'",
        ))
        .await
        .unwrap();
    let names: Vec<String> = rows
        .iter()
        .filter_map(|r| r.try_get_by_index::<String>(0).ok())
        .collect();
    for table in ["hosts", "host_groups", "credentials", "trusted_hosts", "settings"] {
        assert!(names.iter().any(|n| n == table), "缺表 {table}");
    }
    assert!(names.len() >= 11, "桌面端 11 表应齐全: {names:?}");
}

#[tokio::test]
async fn backup_raw_roundtrip_and_restore() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;

    let created = store::hosts_create(draft("backuped")).await.unwrap();
    let export = backup::export(None).await.unwrap();
    assert!(export.path.ends_with(".wspbak"));
    assert!(export.size > 0);
    assert!(std::path::Path::new(&export.path).exists());

    let summary = backup::inspect(&export.path, None).await.unwrap();
    assert_eq!(summary.hosts, 1);
    assert!(!summary.encrypted);

    // 删库里的行 → 恢复回来。
    store::hosts_remove(&created.id).await.unwrap();
    assert!(store::hosts_list().await.unwrap().is_empty());
    backup::restore(&export.path, None).await.unwrap();
    let rows = store::hosts_list().await.unwrap();
    assert_eq!(rows.len(), 1);
    assert_eq!(rows[0].id, created.id);

    // 旧库加时间戳后缀保留（桌面端同语义）。
    let kept = std::fs::read_dir(dir.path())
        .unwrap()
        .filter_map(|e| e.ok())
        .any(|e| e.file_name().to_string_lossy().contains("pre_restore_"));
    assert!(kept, "恢复前应保留旧库文件");
}

#[tokio::test]
async fn backup_probe_reads_header_only() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;
    store::hosts_create(draft("probe")).await.unwrap();

    // 明文容器 / 加密容器 / 裸 SQLite 三种头的判定。
    let raw = backup::export(None).await.unwrap();
    assert!(!backup::probe(&raw.path).await.unwrap());
    let enc = backup::export(Some("pw")).await.unwrap();
    assert!(backup::probe(&enc.path).await.unwrap());
    // 探针不解密：无口令也能判定加密位。
    assert!(backup::inspect(&enc.path, None).await.is_err());

    raw_exec("PRAGMA wal_checkpoint(TRUNCATE)").await;
    let bare = dir.path().join("bare.db");
    std::fs::copy(dir.path().join("winssh-pro.db"), &bare).unwrap();
    assert!(!backup::probe(bare.to_str().unwrap()).await.unwrap());

    // 坏魔数 / 短文件 / 不支持版本：与 decrypt 同口径报错。
    let junk = dir.path().join("junk.wspbak");
    std::fs::write(&junk, b"not a backup at all").unwrap();
    assert!(backup::probe(junk.to_str().unwrap()).await.is_err());
    let short = dir.path().join("short.wspbak");
    std::fs::write(&short, b"WSP").unwrap();
    assert!(backup::probe(short.to_str().unwrap()).await.is_err());
    let future_ver = dir.path().join("future.wspbak");
    let mut bytes = std::fs::read(&raw.path).unwrap();
    bytes[6] = 99;
    std::fs::write(&future_ver, &bytes).unwrap();
    assert!(backup::probe(future_ver.to_str().unwrap()).await.is_err());
}

#[tokio::test]
async fn wspbak_byte_format_cross_compat_with_upstream() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;
    store::hosts_create(draft("cross")).await.unwrap();

    // 正向：引擎导出 → 上游原函数解密 → 裸 SQLite。
    let export = backup::export(Some("pw")).await.unwrap();
    let bytes = std::fs::read(&export.path).unwrap();
    let raw = winssh_backup::decrypt_backup(&bytes, Some("pw")).unwrap();
    assert!(raw.starts_with(b"SQLite format 3\0"), "解密后应是裸库");
    assert!(
        winssh_backup::decrypt_backup(&bytes, Some("wrong")).is_err(),
        "错口令必须失败"
    );
    let summary = backup::inspect(&export.path, Some("pw")).await.unwrap();
    assert!(summary.encrypted);
    assert_eq!(summary.hosts, 1);
    assert!(backup::inspect(&export.path, None).await.is_err());

    // 反向：上游原函数加密 → 引擎 inspect/restore。
    raw_exec("PRAGMA wal_checkpoint(TRUNCATE)").await;
    let db_bytes = std::fs::read(dir.path().join("winssh-pro.db")).unwrap();
    let container = winssh_backup::encrypt_backup(&db_bytes, Some("pw2")).unwrap();
    let foreign = dir.path().join("foreign.wspbak");
    std::fs::write(&foreign, &container).unwrap();
    let summary = backup::inspect(foreign.to_str().unwrap(), Some("pw2"))
        .await
        .unwrap();
    assert_eq!(summary.hosts, 1);
    store::hosts_remove(
        &store::hosts_list().await.unwrap()[0].id,
    )
    .await
    .unwrap();
    backup::restore(foreign.to_str().unwrap(), Some("pw2"))
        .await
        .unwrap();
    assert_eq!(store::hosts_list().await.unwrap().len(), 1);
}