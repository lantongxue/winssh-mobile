//! 远程备份同步测试（§6.5 P1）：配置 serde 口径、Region 推断、WebDAV 路径
//! 折算、S3 接线，以及对着回环假 WebDAV 服务器的完整备份/恢复/保留策略往返。
//! S3 落点与 WebDAV 折成同一套四动作（BackupStore），wire 语义由 WebDAV 侧
//! 对着真请求验证；S3 侧验证参数解析与错误口径（SigV4 实网不在单元测试内）。

use std::collections::HashMap;

use super::fake_webdav::{FakeServer, PASSWORD, USER};
use super::{init_engine, test_lock};
use crate::api::types::HostRow;
use crate::engine::backup_config::{
    self, BackupConfig, BackupProtocol, S3Addressing, find_s3_preset, infer_region,
};
use crate::engine::s3::{self, S3ConnParams};
use crate::engine::webdav::{mount_of, panel_of_href, request_path};
use crate::engine::{remote_backup, store};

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
        tags: vec![],
        sort_order: 0,
        favorites: String::new(),
        passthrough: HashMap::new(),
    }
}

fn webdav_config(server: &FakeServer) -> BackupConfig {
    let mut config = BackupConfig::default();
    config.protocol = BackupProtocol::Webdav;
    config.webdav.endpoint = server.endpoint();
    config.webdav.root = "/winssh_backups".into();
    config.webdav.username = USER.into();
    config.webdav.password = PASSWORD.into();
    config
}

#[test]
fn config_serde_matches_desktop_defaults() {
    // 出厂档与桌面端 BackupConfig::default() 一字不差（经同一份 SQLite 互通）。
    let config = BackupConfig::default();
    let json = serde_json::to_value(&config).unwrap();
    assert_eq!(json["protocol"], "webdav");
    assert_eq!(json["interval_mins"], 60);
    assert_eq!(json["retention_count"], 10);
    assert_eq!(json["enabled"], false);
    assert_eq!(json["webdav"]["root"], "/winssh_backups");
    assert_eq!(json["s3"]["preset"], "aws");
    assert_eq!(json["s3"]["endpoint"], "https://s3.amazonaws.com");
    assert_eq!(json["s3"]["region"], "us-east-1");
    assert_eq!(json["s3"]["root"], "winssh_backups");
    assert_eq!(json["s3"]["path_style"], true);

    // 部分 JSON（老库缺字段）落出厂档；往返相等。
    let partial: BackupConfig = serde_json::from_str(r#"{"enabled":true}"#).unwrap();
    assert!(partial.enabled);
    assert_eq!(partial.interval_mins, 60);
    assert_eq!(partial.s3, config.s3);
    let roundtrip: BackupConfig = serde_json::from_str(&serde_json::to_string(&config).unwrap()).unwrap();
    assert_eq!(roundtrip, config);
}

#[test]
fn region_inference_matches_desktop() {
    assert_eq!(infer_region("https://oss-cn-hangzhou.aliyuncs.com").as_deref(), Some("oss-cn-hangzhou"));
    assert_eq!(infer_region("cos.ap-guangzhou.myqcloud.com").as_deref(), Some("ap-guangzhou"));
    assert_eq!(infer_region("https://s3.us-east-1.amazonaws.com").as_deref(), Some("us-east-1"));
    assert_eq!(infer_region("s3.amazonaws.com").as_deref(), Some("us-east-1"));
    assert_eq!(infer_region("s3.cn-east-1.qiniucs.com").as_deref(), Some("cn-east-1"));
    assert_eq!(infer_region("http://127.0.0.1:9000"), None);
    assert_eq!(infer_region("minio.internal.example"), None);
}

#[test]
fn webdav_path_folding_matches_desktop() {
    assert_eq!(mount_of("/dav/"), "/dav");
    assert_eq!(mount_of("/"), "");
    assert_eq!(request_path("/dav", "/备份/a b.txt"), "dav/%E5%A4%87%E4%BB%BD/a%20b.txt");
    assert_eq!(request_path("", "/a/b"), "a/b");
    assert_eq!(panel_of_href("/dav", "https://host/dav/a%20b.txt"), "/a b.txt");
    assert_eq!(panel_of_href("/dav", "/dav/a"), "/a");
    // 挂载点按整段减：/dav 不能把 /dav2/x 减成 2/x。
    assert_eq!(panel_of_href("/dav", "/dav2/x"), "/dav2/x");
}

#[test]
fn s3_params_and_presets_match_desktop() {
    // 端点留空 → AWS 地域端点；Region 留空 → 端点推断。
    let params = S3ConnParams::new("", "ak", "sk", "us-west-2", S3Addressing::Path);
    assert_eq!(params.endpoint, "https://s3.us-west-2.amazonaws.com");
    assert_eq!(s3::resolve_region("", "https://oss-cn-hangzhou.aliyuncs.com"), "oss-cn-hangzhou");
    assert_eq!(s3::resolve_region("", "http://127.0.0.1:9000"), "us-east-1");

    // 预设五档事实（path_style = !VirtualHost）。
    assert!(find_s3_preset("aws").unwrap().path_style);
    assert!(!find_s3_preset("aliyun").unwrap().path_style);
    assert!(!find_s3_preset("tencent").unwrap().path_style);
    assert!(find_s3_preset("minio").unwrap().path_style);
    assert_eq!(backup_config::S3_PRESETS.len(), 5);

    // 错误口径：404 判定 + XML Code/Message 抽取。
    assert!(s3::is_not_found(&s3::S3Error::HttpFailWithBody(404, String::new())));
    let described = s3::describe(&s3::S3Error::HttpFailWithBody(
        403,
        "<Error><Code>SignatureDoesNotMatch</Code><Message>bad key</Message></Error>".into(),
    ));
    assert_eq!(described, "HTTP 403 SignatureDoesNotMatch: bad key");
}

#[tokio::test]
async fn webdav_remote_backup_full_roundtrip() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;
    let server = FakeServer::start().await;
    store::hosts_create(draft("remote")).await.unwrap();
    let config = webdav_config(&server);

    // 连通性测试。
    remote_backup::test_connection(&config).await.unwrap();

    // 备份：落点路径 {挂载点}/{root}/{文件名}，容器魔数在服务器上可见。
    let name = remote_backup::perform(&config).await.unwrap();
    assert!(name.starts_with("winssh_backup_") && name.ends_with(".wspbak"));
    assert!(server.is_dir("/winssh_backups"));
    let bytes = server.file(&format!("/winssh_backups/{name}")).unwrap();
    assert!(bytes.starts_with(b"WSPBAK"));

    // 清单：最新排前，updated_at 从文件名解析。
    let files = remote_backup::list(&config).await.unwrap();
    assert_eq!(files.len(), 1);
    assert_eq!(files[0].name, name);
    assert!(files[0].updated_at.is_some());
    assert_eq!(files[0].size, bytes.len() as i64);

    // 配置已落库（backup.config 键，含上次备份状态）。
    let saved = backup_config::load().await.unwrap();
    assert!(saved.last_backup_at.is_some());
    assert_eq!(saved.last_backup_status.as_deref(), Some("备份成功"));

    // 删行 → 远端整库恢复回来（旧库保留）。
    let rows = store::hosts_list().await.unwrap();
    store::hosts_remove(&rows[0].id).await.unwrap();
    remote_backup::restore(&config, &name, None).await.unwrap();
    assert_eq!(store::hosts_list().await.unwrap().len(), 1);

    // 删除副本；拒绝非备份文件名（防顺着 root 删到别的东西）。
    remote_backup::delete(&config, &name).await.unwrap();
    assert!(remote_backup::list(&config).await.unwrap().is_empty());
    assert!(remote_backup::delete(&config, "../etc/passwd").await.is_err());
    assert!(remote_backup::restore(&config, "evil.db", None).await.is_err());
}

#[tokio::test]
async fn webdav_encrypted_remote_roundtrip() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;
    let server = FakeServer::start().await;
    store::hosts_create(draft("enc")).await.unwrap();
    let mut config = webdav_config(&server);
    config.encrypt = true;
    config.password = "pw".into();

    let name = remote_backup::perform(&config).await.unwrap();
    let bytes = server.file(&format!("/winssh_backups/{name}")).unwrap();
    assert_eq!(bytes[7], 1, "加密标志位");

    // 错口令恢复失败；正口令恢复成功。
    assert!(remote_backup::restore(&config, &name, Some("wrong")).await.is_err());
    assert!(remote_backup::restore(&config, &name, None).await.is_err());
    let rows = store::hosts_list().await.unwrap();
    store::hosts_remove(&rows[0].id).await.unwrap();
    remote_backup::restore(&config, &name, Some("pw")).await.unwrap();
    assert_eq!(store::hosts_list().await.unwrap().len(), 1);
}

#[tokio::test]
async fn webdav_retention_keeps_newest() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;
    let server = FakeServer::start().await;
    let mut config = webdav_config(&server);
    config.retention_count = 2;

    // 三份旧副本（文件名时间戳倒序可排）+ 本次备份 = 4 份，保留最新 2 份。
    for stamp in ["20260101_000000", "20260102_000000", "20260103_000000"] {
        server.put_file(&format!("/winssh_backups/winssh_backup_{stamp}.wspbak"), b"WSPBAK\x01\x00old");
    }
    let name = remote_backup::perform(&config).await.unwrap();
    let files = remote_backup::list(&config).await.unwrap();
    assert_eq!(files.len(), 2);
    assert_eq!(files[0].name, name); // 本次最新
    assert_eq!(files[1].name, "winssh_backup_20260103_000000.wspbak");
    assert!(server.file("/winssh_backups/winssh_backup_20260101_000000.wspbak").is_none());
}

#[tokio::test]
async fn auto_check_respects_enabled_and_interval() {
    let _lock = test_lock().lock().await;
    let dir = tempfile::tempdir().unwrap();
    init_engine(dir.path()).await;
    let server = FakeServer::start().await;
    let mut config = webdav_config(&server);

    // 未开启 → 不跑。
    backup_config::save(&config).await.unwrap();
    assert!(!remote_backup::auto_check().await.unwrap());

    // 开启且无上次备份时间 → 跑一次。
    config.enabled = true;
    config.interval_mins = 60;
    backup_config::save(&config).await.unwrap();
    assert!(remote_backup::auto_check().await.unwrap());
    assert_eq!(remote_backup::list(&config).await.unwrap().len(), 1);

    // 刚备份过、间隔未满 → 不跑。
    assert!(!remote_backup::auto_check().await.unwrap());

    // 上次备份时间推到两小时前 → 到期再跑。
    let mut due = backup_config::load().await.unwrap();
    due.last_backup_at = Some(
        (chrono::Local::now() - chrono::Duration::hours(2))
            .format("%Y-%m-%d %H:%M:%S")
            .to_string(),
    );
    backup_config::save(&due).await.unwrap();
    assert!(remote_backup::auto_check().await.unwrap());
}
