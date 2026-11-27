//! 边界数据类型：与 lib/native/api.dart 的模型一一对应（列名/枚举口径与桌面端一致）。
//!
//! 整数一律 i64（Dart int 64 位）；时间戳毫秒 i64；桌面端时间字符串
//! `YYYY-MM-DD HH:MM:SS` 原样透传（created_at 等）。

use std::collections::HashMap;

/// 引擎错误。Dart 包装层归一：Sftp → mock_sftp.dart 的 SftpError（UI 已按 code 消费），
/// Message → 普通异常文案，Unavailable → NativeUnavailableException。
#[derive(Debug, Clone, thiserror::Error)]
pub enum EngineError {
    #[error("{message}")]
    Message { message: String },
    /// SFTP 状态码口径（ENOENT/EACCES/…，与 mock SftpError 一致）。
    #[error("SftpError({code})")]
    Sftp { code: String },
    #[error("NativeUnavailableException({capability})")]
    Unavailable { capability: String },
}

impl EngineError {
    pub fn msg(message: impl Into<String>) -> Self {
        Self::Message {
            message: message.into(),
        }
    }
}

impl From<anyhow::Error> for EngineError {
    fn from(error: anyhow::Error) -> Self {
        Self::msg(format!("{error:#}"))
    }
}

impl From<sea_orm::DbErr> for EngineError {
    fn from(error: sea_orm::DbErr) -> Self {
        Self::msg(error.to_string())
    }
}

// ── 数据模型 ──────────────────────────────────────────────────

/// hosts 表行镜像。`passthrough` 携带 App 不解析的列（forwards/proxy/各 *_settings
/// 及未来新增列），写回时原样落库，绝不置空覆盖（§6.2）。
/// promptEveryTime 不在库列中（settings app.prompt_hosts），由 Dart 控制器叠加。
#[derive(Debug, Clone)]
pub struct HostRow {
    pub id: String,
    pub group_id: i64,
    pub name: String,
    pub user: String,
    pub hostname: String,
    pub port: i64,
    pub platform: String,
    pub kind: String,
    pub auth_method: String,
    pub password: String,
    pub key_content: String,
    pub key_passphrase: String,
    pub tags: Vec<String>,
    pub sort_order: i64,
    pub favorites: String,
    pub passthrough: HashMap<String, String>,
}

#[derive(Debug, Clone)]
pub struct HostGroup {
    pub id: i64,
    pub name: String,
    pub sort_order: i64,
}

#[derive(Debug, Clone)]
pub struct CredentialEntry {
    pub id: String,
    pub name: String,
    pub kind: String,
    pub fingerprint: String,
    pub algorithm: String,
    pub encrypted: bool,
    pub created_at: String,
}

#[derive(Debug, Clone)]
pub struct ImportedKey {
    pub id: String,
    pub algorithm: String,
    pub fingerprint: String,
    pub encrypted: bool,
}

#[derive(Debug, Clone)]
pub struct TrustedHostEntry {
    pub hostname: String,
    pub port: i64,
    pub key_type: String,
    pub fingerprint: String,
    pub created_at: String,
    pub last_seen: String,
}

// ── SSH 会话 ──────────────────────────────────────────────────

#[derive(Debug, Clone)]
pub struct ConnectOptions {
    pub host: String,
    pub port: i64,
    pub username: String,
    pub keepalive_secs: i64,
    pub connect_timeout_ms: i64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SessionStateKind {
    Connecting,
    Hostkey,
    Auth,
    Ready,
    Disconnected,
    Failed,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum HostKeyStatusKind {
    Unknown,
    Changed,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AuthMethodKind {
    Password,
    Publickey,
}

/// 会话事件单流（保序：state 先于同阶段的 hostkey/auth 事件）。
/// Dart 包装层解复用回 §3.5 的五条 Stream。
#[derive(Debug, Clone)]
pub enum SessionEvent {
    State {
        state: SessionStateKind,
        reason: Option<String>,
    },
    HostKey {
        status: HostKeyStatusKind,
        key_type: String,
        fingerprint_sha256: String,
    },
    Auth {
        methods: Vec<AuthMethodKind>,
        failure: Option<String>,
    },
    Data {
        data: String,
    },
    Exit {
        code: Option<i32>,
    },
}

// ── SFTP ──────────────────────────────────────────────────────

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RemoteEntryKind {
    File,
    Dir,
    Link,
    Other,
}

#[derive(Debug, Clone)]
pub struct RemoteEntry {
    pub name: String,
    pub kind: RemoteEntryKind,
    pub size: i64,
    pub mtime_ms: i64,
    pub mode: i64,
    pub uid: i64,
    pub gid: i64,
    pub link_target: Option<String>,
}

// ── 传输引擎 ──────────────────────────────────────────────────

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TransferDirection {
    Up,
    Down,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TransferState {
    Queued,
    Running,
    Done,
    Failed,
    Cancelled,
}

#[derive(Debug, Clone)]
pub struct TransferProgress {
    pub id: String,
    pub direction: TransferDirection,
    pub session_id: String,
    pub remote_path: String,
    pub local_path: String,
    pub done: i64,
    pub total: i64,
    pub bytes_per_sec: i64,
    pub state: TransferState,
    pub error: Option<String>,
    pub host_label: String,
    pub created_at_ms: i64,
}

// ── 备份 ──────────────────────────────────────────────────────

#[derive(Debug, Clone)]
pub struct BackupSummary {
    pub hosts: i64,
    pub credentials: i64,
    pub trusted_hosts: i64,
    pub encrypted: bool,
}

#[derive(Debug, Clone)]
pub struct BackupExport {
    pub path: String,
    pub size: i64,
}

/// 远端备份副本元数据（桌面端 BackupRemoteFile 同口径；size 按 App 惯例 i64）。
#[derive(Debug, Clone)]
pub struct BackupRemoteFile {
    pub name: String,
    pub size: i64,
    pub updated_at: Option<String>,
}

/// S3 服务商预设（UI 下拉用；事实与桌面端备份页五档同源）。
#[derive(Debug, Clone)]
pub struct S3PresetInfo {
    pub id: String,
    pub name: String,
    pub default_endpoint: String,
    pub default_region: String,
    pub path_style: bool,
}
