//! 远程备份同步配置（design §6.5 P1）：与桌面端同键 `backup.config`、同 JSON 字段。
//!
//! ── 复用预案（R3）──────────────────────────────────────────────
//! 下方「逐字副本」段为桌面端 `winssh-pro/crates/winssh-backup/src/lib.rs`
//! 的配置模型（`BackupProtocol` / `WebdavConfig` / `S3Config` / `BackupConfig`）
//! 与 `winssh-domain/src/settings/s3.rs` 的 `S3Addressing` / `infer_region`
//! 的逐字复制（2026-11-27 核实）。整 crate 经 s3/webdav → domain → gpui_kit
//! 依赖桌面 GUI，移动端不可整包复用，故按 design §6.5 预案复制。
//! **同步规则**：上游这些类型或字段变更时本段逐字同步——配置经同一份
//! SQLite 在两端互通，serde 口径（snake_case / 默认值）一字不能差。
//! S3 预设事实来自 `winssh-s3/src/presets.rs`，名字来自 `winssh-backup`
//! 的 `S3_PRESETS`（备份页那五档）；上游拆出无 GUI 依赖的小 crate 后改回
//! path 依赖（单一事实来源）。

use serde::{Deserialize, Serialize};

use crate::api::types::EngineError;

/// settings 表键名（桌面端 setting_service.rs BACKUP_CONFIG_KEY 同款）。
pub const BACKUP_CONFIG_KEY: &str = "backup.config";

// ── 逐字副本 开始（源：winssh-backup/src/lib.rs 配置模型）──────────

/// 备份协议类型。
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum BackupProtocol {
    #[default]
    Webdav,
    S3,
}

impl BackupProtocol {
    pub const ALL: [Self; 2] = [Self::Webdav, Self::S3];

    pub fn as_str(&self) -> &'static str {
        match self {
            Self::Webdav => "webdav",
            Self::S3 => "s3",
        }
    }

    pub fn from_str_or_default(s: &str) -> Self {
        match s.to_ascii_lowercase().as_str() {
            "s3" => Self::S3,
            _ => Self::Webdav,
        }
    }
}

/// WebDAV 配置。
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct WebdavConfig {
    /// 服务器完整地址，如 `https://dav.jianguoyun.com/dav/`。
    #[serde(default)]
    pub endpoint: String,
    /// 备份根目录，如 `/winssh_backups`。
    #[serde(default = "default_backup_dir")]
    pub root: String,
    /// 认证用户名。
    #[serde(default)]
    pub username: String,
    /// 认证密码或应用授权码。
    #[serde(default)]
    pub password: String,
}

impl Default for WebdavConfig {
    fn default() -> Self {
        Self {
            endpoint: String::new(),
            root: default_backup_dir(),
            username: String::new(),
            password: String::new(),
        }
    }
}

fn default_backup_dir() -> String {
    "/winssh_backups".to_string()
}

/// S3 兼容协议配置。
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct S3Config {
    /// 预设标识符（"aws" | "aliyun" | "tencent" | "qiniu" | "custom"）。
    #[serde(default = "default_preset")]
    pub preset: String,
    /// 节点服务地址（Endpoint）。
    #[serde(default)]
    pub endpoint: String,
    /// 存储区域（Region）。
    #[serde(default)]
    pub region: String,
    /// 存储桶名称（Bucket）。
    #[serde(default)]
    pub bucket: String,
    /// 存储根目录 / 前缀路径。
    #[serde(default = "default_s3_root")]
    pub root: String,
    /// 访问密钥 Access Key ID。
    #[serde(default)]
    pub access_key_id: String,
    /// 访问私钥 Secret Access Key。
    #[serde(default)]
    pub secret_access_key: String,
    /// 是否使用路径寻址模式（Path-Style，MinIO/Ceph 常需要开启）。
    #[serde(default)]
    pub path_style: bool,
}

fn default_preset() -> String {
    "aws".to_string()
}

fn default_s3_root() -> String {
    "winssh_backups".to_string()
}

impl Default for S3Config {
    fn default() -> Self {
        let aws = &S3_PRESETS[0];
        Self {
            preset: aws.id.to_string(),
            endpoint: aws.default_endpoint.to_string(),
            region: aws.default_region.to_string(),
            bucket: String::new(),
            root: default_s3_root(),
            access_key_id: String::new(),
            secret_access_key: String::new(),
            path_style: aws.path_style,
        }
    }
}

/// 完整的数据备份同步配置。
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct BackupConfig {
    /// 是否开启定时自动备份。
    #[serde(default)]
    pub enabled: bool,
    /// 当前选用的协议。
    #[serde(default)]
    pub protocol: BackupProtocol,
    /// 备份频率（分钟）。默认 60 分钟。
    #[serde(default = "default_interval_mins")]
    pub interval_mins: u32,
    /// 保留副本数。默认 10 份。
    #[serde(default = "default_retention_count")]
    pub retention_count: u32,
    /// 是否开启备份加密。
    #[serde(default)]
    pub encrypt: bool,
    /// AES 加密密码。若为空或未开启加密，则直接进行裸备份。
    #[serde(default)]
    pub password: String,
    /// WebDAV 配置。
    #[serde(default)]
    pub webdav: WebdavConfig,
    /// S3 配置。
    #[serde(default)]
    pub s3: S3Config,
    /// 上次成功备份的时间戳记录（ISO 格式或人类可读）。
    #[serde(default)]
    pub last_backup_at: Option<String>,
    /// 上次备份执行结果状态描述。
    #[serde(default)]
    pub last_backup_status: Option<String>,
}

fn default_interval_mins() -> u32 {
    60
}

fn default_retention_count() -> u32 {
    10
}

impl Default for BackupConfig {
    fn default() -> Self {
        Self {
            enabled: false,
            protocol: BackupProtocol::default(),
            interval_mins: default_interval_mins(),
            retention_count: default_retention_count(),
            encrypt: false,
            password: String::new(),
            webdav: WebdavConfig::default(),
            s3: S3Config::default(),
            last_backup_at: None,
            last_backup_status: None,
        }
    }
}

// ── 逐字副本 结束（配置模型）────────────────────────────────────

// ── 逐字副本 开始（源：winssh-domain/src/settings/s3.rs 寻址与推断）──

/// 寻址风格。S3 兼容服务商分两派：
///
/// - **路径风格（path style）**：`https://endpoint/bucket/key`。出厂档，
///   MinIO、Ceph 等自建服务吃这一派。
/// - **虚拟主机风格（virtual-host style）**：`https://bucket.endpoint/key`。
///   阿里云 OSS、腾讯云 COS 等只认这一派 —— 不开它就连不上。
///
/// `Auto` 按路径风格发（与 `Path` 同一个发法）；服务商预设选中时预填该家
/// 的正确档位，用户可随时改。
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum S3Addressing {
    #[default]
    Auto,
    Path,
    VirtualHost,
}

/// 从端点地址推断签名用的 Region。
///
/// 服务商的端点地址通常自带地域，照着扒出来就够签名用了：
///
/// - `oss-cn-hangzhou.aliyuncs.com` → `oss-cn-hangzhou`
/// - `cos.ap-guangzhou.myqcloud.com` → `ap-guangzhou`
/// - `s3.us-east-1.amazonaws.com` → `us-east-1`；`s3.amazonaws.com` → `us-east-1`
/// - `s3.cn-east-1.qiniucs.com` → `cn-east-1`
///
/// 推断不出（IP、自定义域名）返回 `None`，调用方决定要不要让用户手填。
pub fn infer_region(endpoint: &str) -> Option<String> {
    // 剥掉 scheme 与端口、收尾的斜杠，只留 host。
    let host = endpoint
        .trim()
        .trim_end_matches('/')
        .split_once("://")
        .map(|(_, rest)| rest)
        .unwrap_or(endpoint);
    let host = host.split(['/', '?']).next().unwrap_or(host);
    let host = host.split_once(':').map(|(h, _)| h).unwrap_or(host);
    if host.is_empty() {
        return None;
    }
    // 纯 IP 没有地域可推断。
    if host.split('.').all(|segment| segment.parse::<u8>().is_ok()) {
        return None;
    }

    let segments: Vec<&str> = host.split('.').filter(|s| !s.is_empty()).collect();
    match segments.as_slice() {
        // oss-cn-hangzhou.aliyuncs.com
        [region, "aliyuncs", "com"] if region.starts_with("oss-") => {
            Some((*region).to_string())
        }
        // cos.ap-guangzhou.myqcloud.com
        ["cos", region, "myqcloud", "com"] => Some((*region).to_string()),
        // 服务商注册域（amazonaws / qiniucs）前的那一段就是 region：
        // s3.us-east-1.amazonaws.com → us-east-1
        // s3.amazonaws.com → us-east-1（裸 s3 折回 us-east-1）
        // s3.cn-north-1.amazonaws.com.cn → cn-north-1
        // s3.cn-east-1.qiniucs.com → cn-east-1
        // s3-cn-east-1.qiniucs.com → cn-east-1
        _ => segments
            .iter()
            .position(|s| *s == "amazonaws" || *s == "qiniucs")
            .filter(|&pos| pos > 0)
            .and_then(|pos| {
                let segment = segments[pos - 1];
                s3_region_of(segment).or_else(|| Some(segment.to_string()))
            }),
    }
}

/// 把 `s3.{region}` / `s3-{region}` / 裸 `s3` 这一段折成 region，
/// 裸 `s3`（AWS 全局端点）按 AWS 惯例折回 `us-east-1`。
fn s3_region_of(segment: &str) -> Option<String> {
    if segment == "s3" {
        return Some("us-east-1".to_string());
    }
    let region = segment
        .strip_prefix("s3.")
        .or_else(|| segment.strip_prefix("s3-"))?;
    (!region.is_empty()).then(|| region.to_string())
}

// ── 逐字副本 结束（寻址与推断）──────────────────────────────────

/// S3 服务商预设（备份页那五档）。事实来自 `winssh-s3/src/presets.rs`，
/// 名字来自 `winssh-backup` 的 `S3_PRESETS`；`path_style = !VirtualHost`。
/// 预设 id 是落库的稳定键，只能新增、不能改名（上游同款约束）。
pub struct S3Preset {
    pub id: &'static str,
    pub name: &'static str,
    pub default_endpoint: &'static str,
    pub default_region: &'static str,
    pub path_style: bool,
}

pub const S3_PRESETS: &[S3Preset] = &[
    S3Preset {
        id: "aws",
        name: "Amazon S3",
        default_endpoint: "https://s3.amazonaws.com",
        default_region: "us-east-1",
        path_style: true,
    },
    S3Preset {
        id: "aliyun",
        name: "阿里云 OSS",
        default_endpoint: "https://oss-cn-hangzhou.aliyuncs.com",
        default_region: "",
        path_style: false,
    },
    S3Preset {
        id: "tencent",
        name: "腾讯云 COS",
        default_endpoint: "https://cos.ap-guangzhou.myqcloud.com",
        default_region: "",
        path_style: false,
    },
    S3Preset {
        id: "qiniu",
        name: "七牛云 Kodo",
        default_endpoint: "https://s3.cn-east-1.qiniucs.com",
        default_region: "cn-east-1",
        path_style: false,
    },
    S3Preset {
        id: "minio",
        name: "自定义 / MinIO",
        default_endpoint: "http://127.0.0.1:9000",
        default_region: "",
        path_style: true,
    },
];

#[allow(dead_code)] // 上游同款 API；预设查找（测试覆盖，UI 经 frb 取预设表）。
pub fn find_s3_preset(id: &str) -> Option<&'static S3Preset> {
    S3_PRESETS.iter().find(|preset| preset.id == id)
}

/// 备份副本文件名口径（桌面端 backup_service.rs `is_backup_filename` 逐字同款）：
/// 纯文件名、`winssh_backup_` 前缀、`.wspbak` 或 `.db` 后缀。
pub fn is_backup_filename(name: &str) -> bool {
    !name.contains('/')
        && !name.contains('\\')
        && name.starts_with("winssh_backup_")
        && (name.ends_with(".wspbak") || name.ends_with(".db"))
}

/// 库里那份备份同步配置。没写过就是出厂档（未开启）——桌面端
/// `load_backup_config` 同语义：坏 JSON 报错，不静默退回出厂档。
pub async fn load() -> Result<BackupConfig, EngineError> {
    let raw = crate::engine::store::settings_get(BACKUP_CONFIG_KEY).await?;
    match raw {
        Some(json) if !json.trim().is_empty() => serde_json::from_str(&json)
            .map_err(|e| EngineError::msg(format!("解析备份配置失败: {e}"))),
        _ => Ok(BackupConfig::default()),
    }
}

/// 写回备份同步配置（桌面端 `save_backup_config` 同键同 JSON）。
pub async fn save(config: &BackupConfig) -> Result<(), EngineError> {
    let encoded =
        serde_json::to_string(config).map_err(|e| EngineError::msg(format!("序列化备份配置失败: {e}")))?;
    crate::engine::store::settings_set(BACKUP_CONFIG_KEY, &encoded).await
}
