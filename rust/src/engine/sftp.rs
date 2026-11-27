//! SFTP：同一 SSH 连接上的独立子系统通道（§3.5），russh-sftp 3.x 传输无关，
//! 字节流从 `channel.into_stream()` 喂入。浏览与传输各开各的通道，互不阻塞。

use std::sync::Arc;
use std::time::Duration;

use russh::ChannelMsg;
use russh_sftp::client::SftpSession;
use russh_sftp::client::error::Error as SftpError;
use russh_sftp::protocol::StatusCode;

use crate::api::types::{EngineError, RemoteEntry, RemoteEntryKind};
use crate::engine::db::engine;

/// SFTP 状态码 → UI 消费的 errno 口径（sftp_controller.errorText）。
/// v3 协议的 Failure 是笼统码，不猜测具体 errno，落 EFAIL（UI 显示通用文案）。
fn map_error(error: SftpError) -> EngineError {
    match error {
        SftpError::Status(status) => {
            let code = match status.status_code {
                StatusCode::NoSuchFile => "ENOENT",
                StatusCode::PermissionDenied => "EACCES",
                _ => "EFAIL",
            };
            EngineError::Sftp {
                code: code.to_owned(),
            }
        }
        other => EngineError::msg(other.to_string()),
    }
}

/// 在会话连接上开一条 SFTP 子系统通道。
pub async fn open(session_id: &str) -> Result<Arc<SftpSession>, EngineError> {
    let session = engine()
        .sessions
        .lock()
        .unwrap()
        .get(session_id)
        .cloned()
        .ok_or_else(|| EngineError::msg(format!("unknown session: {session_id}")))?;
    let handle = session
        .handle()
        .ok_or_else(|| EngineError::msg("会话未就绪"))?;
    let mut channel = handle
        .channel_open_session()
        .await
        .map_err(|e| EngineError::msg(format!("打开 SFTP 通道失败: {e}")))?;
    channel
        .request_subsystem(true, "sftp")
        .await
        .map_err(|e| EngineError::msg(format!("请求 SFTP 子系统失败: {e}")))?;
    // request_subsystem(true) 只是发出请求，回音要自己读（桌面端同款）。
    let reply = tokio::time::timeout(Duration::from_secs(20), async {
        while let Some(message) = channel.wait().await {
            match message {
                ChannelMsg::Success => return Ok(()),
                ChannelMsg::Failure => {
                    return Err(EngineError::msg("该服务器未提供 SFTP 子系统"));
                }
                ChannelMsg::Close => {
                    return Err(EngineError::msg("SFTP 通道被提前关闭"));
                }
                _ => {}
            }
        }
        Err(EngineError::msg("SFTP 通道已断开"))
    })
    .await
    .map_err(|_| EngineError::msg("SFTP 子系统握手超时"))??;
    let _ = reply;
    let sftp = SftpSession::new(channel.into_stream())
        .await
        .map_err(map_error)?;
    Ok(Arc::new(sftp))
}

fn entry_kind(file_type: russh_sftp::protocol::FileType) -> RemoteEntryKind {
    if file_type.is_dir() {
        RemoteEntryKind::Dir
    } else if file_type.is_symlink() {
        RemoteEntryKind::Link
    } else if file_type.is_file() {
        RemoteEntryKind::File
    } else {
        RemoteEntryKind::Other
    }
}

fn to_entry(name: String, meta: &russh_sftp::protocol::FileAttributes) -> RemoteEntry {
    RemoteEntry {
        name,
        kind: entry_kind(meta.file_type()),
        size: meta.size.unwrap_or(0) as i64,
        mtime_ms: meta.mtime.unwrap_or(0) as i64 * 1000,
        mode: meta.permissions.unwrap_or(0) as i64,
        uid: meta.uid.unwrap_or(0) as i64,
        gid: meta.gid.unwrap_or(0) as i64,
        link_target: None,
    }
}

pub async fn real_path(sftp: &SftpSession, path: &str) -> Result<String, EngineError> {
    sftp.canonicalize(path).await.map_err(map_error)
}

pub async fn list(sftp: &SftpSession, path: &str) -> Result<Vec<RemoteEntry>, EngineError> {
    let dir = sftp.read_dir(path).await.map_err(map_error)?;
    let mut entries = Vec::new();
    for entry in dir {
        let mut item = to_entry(entry.file_name(), &entry.metadata());
        if item.kind == RemoteEntryKind::Link {
            item.link_target = sftp.read_link(entry.path()).await.ok();
        }
        entries.push(item);
    }
    // 目录优先、名字不区分大小写（与 mock 口径一致，UI 不再排序）。
    entries.sort_by(|a, b| {
        let dir_first = (a.kind == RemoteEntryKind::Dir)
            .cmp(&(b.kind == RemoteEntryKind::Dir))
            .reverse();
        if dir_first != std::cmp::Ordering::Equal {
            return dir_first;
        }
        a.name.to_lowercase().cmp(&b.name.to_lowercase())
    });
    Ok(entries)
}

pub async fn stat(sftp: &SftpSession, path: &str) -> Result<RemoteEntry, EngineError> {
    // lstat 口径：链接本身的信息（浏览器显示 link 类型与目标）。
    let meta = sftp.symlink_metadata(path).await.map_err(map_error)?;
    let name = path
        .rsplit('/')
        .find(|s| !s.is_empty())
        .unwrap_or(path)
        .to_owned();
    let mut entry = to_entry(name, &meta);
    if entry.kind == RemoteEntryKind::Link {
        entry.link_target = sftp.read_link(path).await.ok();
    }
    Ok(entry)
}

pub async fn mkdir(sftp: &SftpSession, path: &str) -> Result<(), EngineError> {
    sftp.create_dir(path).await.map_err(map_error)
}

pub async fn rename(sftp: &SftpSession, from: &str, to: &str) -> Result<(), EngineError> {
    sftp.rename(from, to).await.map_err(map_error)
}

pub async fn remove(sftp: &SftpSession, path: &str) -> Result<(), EngineError> {
    sftp.remove_file(path).await.map_err(map_error)
}

pub async fn remove_dir(
    sftp: &SftpSession,
    path: &str,
    recursive: bool,
) -> Result<(), EngineError> {
    if recursive {
        remove_dir_recursive(sftp, path).await
    } else {
        sftp.remove_dir(path).await.map_err(map_error)
    }
}

fn remove_dir_recursive<'a>(
    sftp: &'a SftpSession,
    path: &'a str,
) -> std::pin::Pin<Box<dyn Future<Output = Result<(), EngineError>> + Send + 'a>> {
    Box::pin(async move {
        let dir = sftp.read_dir(path).await.map_err(map_error)?;
        for entry in dir {
            let child = entry.path();
            if entry.file_type().is_dir() {
                remove_dir_recursive(sftp, &child).await?;
            } else {
                // 符号链接（含指向目录的）按文件删，不跟随。
                sftp.remove_file(&child).await.map_err(map_error)?;
            }
        }
        sftp.remove_dir(path).await.map_err(map_error)
    })
}
